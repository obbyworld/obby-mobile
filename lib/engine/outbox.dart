import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:mime/mime.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/media_rules.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/slashes.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/file_host_token.dart';
import 'package:obby_mobile/engine/saying.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:path/path.dart' as p;

/// Whether the reader can send files in a chat now.
enum FileSending {
  offered,

  /// The server only takes files from people it knows.
  needsLogin,

  /// The file would be readable for everybody who has its address, which nobody
  /// expects in an encrypted chat.
  encrypted,

  /// Private messages wait for the encryption keys.
  keysBlocked,

  /// The engine would refuse a text.
  notHere,
  notOffered,
}

/// Why a message with files came back.
sealed class FileProblem {
  const new();
}

final class UploadFailed extends FileProblem {
  const new(this.failure);

  final UploadFailure failure;
}

final class FileTooLarge extends FileProblem {
  const new(this.mostBytes);

  final int mostBytes;
}

final class FileTypeRefused extends FileProblem {
  const new(this.taken);

  /// What the host takes, where that has a name.
  final Set<MediaKind> taken;
}

/// The host takes other files of the same kind.
final class FileFormatRefused extends FileProblem {
  const new(this.ending);

  final String ending;
}

/// Something about the chat, and not [FileSending.offered].
final class NoFilesHere extends FileProblem {
  const new(this.sending);

  final FileSending sending;
}

enum OtherFileProblem implements FileProblem {
  /// It can tell where the reader was, and we cannot take that out.
  unclean,
  noRoom,
  gone,

  /// It is on a host that the server did not name, so the reader decides about
  /// its address, which is in the draft.
  elsewhere,

  /// The chat took no messages in time.
  notReady,
}

class _Preparing {
  new(this.chat, this.count);

  String chat;
  int count;
}

/// A message whose files are on their way.
final class Outgoing {
  new _(this._chat, this._draft, {required this._isKept})
    : _files = _draft.attachments {
    _stopped.future.ignore();
  }

  String _chat;
  Draft _draft;
  final List<String> _files;
  final bool _isKept;

  /// Whether one that we sent before it is in the draft again.
  bool _comesLater = false;
  final _stopped = Completer<Never>();
  final _settled = Completer<void>();
  Upload? _upload;

  /// Who reads it. A whisper from a channel reaches only one person.
  String get _readers => _draft.answered?.readers ?? _chat;

  /// The names of its files.
  List<String> get names => _files.map(p.basename).toList();

  /// How much of all its files has left, from 0 to 1.
  ValueListenable<double> get progress => _progress;
  final ValueNotifier<double> _progress = ValueNotifier(0);

  void _stop(FileProblem? problem) {
    if (!_stopped.isCompleted) _stopped.completeError(_Stopped(problem));
    _upload?.cancel();
  }
}

class _Stopped implements Exception {
  const new(this.problem);

  /// Null when the reader stopped it.
  final FileProblem? problem;
}

const _diskIsFull = 28;

/// Sends the messages of one server that have files, one after the other. The
/// files go to the file host first, and then the message with their addresses
/// to the chat. When anything goes wrong, all of it returns to the draft.
final class Outbox extends ChangeNotifier {
  new(this._session, this._values, this._drafts, this._gate) {
    _events = _session.events.expand((events) => events).listen(_onEvent);
    _session.encryptionRequests.addListener(_onEncryptionRequest);
  }

  /// How long a message waits for the connection and for its chat.
  @visibleForTesting
  static const patience = Duration(minutes: 1);

  final Session _session;
  final ValueStore _values;
  final Drafts _drafts;
  final Gate _gate;
  late final StreamSubscription<ObbyEvent> _events;

  final List<Outgoing> _outgoing = [];
  final List<_Preparing> _preparing = [];
  final Map<CaseFolded, FileProblem> _problems = {};

  /// Where a file is that we uploaded for a message which came back.
  final Map<String, String> _addresses = {};
  bool _isClosed = false;

  String get _server => _session.server;

  /// What is on its way to [chat], the oldest first.
  List<Outgoing> to(String chat) => [
    for (final message in _outgoing)
      if (_session.fold(message._chat) == _session.fold(chat)) message,
  ];

  /// How many files we prepare for the draft of [chat].
  int preparingFor(String chat) => _preparing
      .where((files) => _session.fold(files.chat) == _session.fold(chat))
      .map((files) => files.count)
      .sum;

  /// Why the last file for [chat], or the last message with files, came back.
  FileProblem? problemIn(String chat) => _problems[_session.fold(chat)];

  void dismissProblem(String chat) {
    if (_problems.remove(_session.fold(chat)) != null) notifyListeners();
  }

  /// Listen to the state, the targets and the keys of the session for changes.
  /// Before a file leaves, [_askSendingTo] has the last word.
  FileSending sendingTo(String chat) {
    if (!_session.isChannel(chat)) {
      if (_session.keys.value.isBlocking) return .keysBlocked;
      if (_isEncrypted(chat)) return .encrypted;
    }
    return switch (_host) {
      OpenHost() => .offered,
      // The engine asks for a token only over an encrypted connection.
      TokenHost() when _endpoint.isSecure =>
        _session.state.value.me.account == null ? .needsLogin : .offered,
      // The button stays where it is while the connection comes back.
      _
          when !_isConnected &&
              _endpoint.isSecure &&
              _values.of(Setting.fileHosts, server: _server).value.isNotEmpty =>
        .offered,
      _ => .notOffered,
    };
  }

  /// The same as [sendingTo], after a question to the engine. Only that knows
  /// each name of the people we encrypt with.
  Future<FileSending> _askSendingTo(String chat) async {
    final sending = sendingTo(chat);
    if (sending != .offered || _session.isChannel(chat)) return sending;
    return await _session.sendsPlain(chat) ?? false ? sending : .notHere;
  }

  /// The engine answers for a private chat once it has the keys.
  bool _mayAsk(String chat) =>
      _session.isChannel(chat) || _session.keys.value != .loading;

  Endpoint get _endpoint => Endpoint.of(_values, _server, now: DateTime.now());

  bool _isEncrypted(String chat) => _session.targets.value.any(
    (target) =>
        _session.fold(target.name) == _session.fold(chat) &&
        target.encryption is! EncryptionStateNone,
  );

  FileHost? get _host {
    final Services(:fileHost, :openFileHosts) = _session.state.value.services;
    bool isAddress(String text) => Uri.tryParse(text) != null;
    return switch (openFileHosts.firstWhereOrNull(isAddress)) {
      final address? => OpenHost(address),
      null when fileHost != null && isAddress(fileHost) => TokenHost(
        fileHost,
        () => _session.fileHostToken(fileHost),
      ),
      null => null,
    };
  }

  GateContext get _context => gateContextOf(
    _values,
    _server,
    trustedOrigins: switch (_session.state.value.services) {
      Services(:final fileHost, :final openFileHosts) => [
        ?fileHost,
        ...openFileHosts,
      ],
    },
  );

  /// Why these files cannot go out, as far as we and the host can tell before
  /// it gets them.
  Future<FileProblem?> check(Iterable<String> attachments) async =>
      _against(await _limits, attachments);

  Future<HostLimits> get _limits async => switch (_host) {
    final host? => await limitsOf(_gate, host, _context),
    null => unknownLimits,
  };

  /// What the host has against a file with this [ending], without its dot.
  Future<FileProblem?> checkEnding(String ending) async {
    final problem = _againstEnding(await _limits, ending);
    if (problem != null) _refuse(ending);
    return problem;
  }

  /// The endings that the host refused since the app started.
  final Set<String> _refused = {};

  void _refuse(String ending) {
    if (_refused.add(ending) && !_isClosed) notifyListeners();
  }

  /// Whether the host may take files with this [ending], as far as we heard.
  bool mayTake(String ending) => !_refused.contains(ending);

  static String _endingOf(String attachment) =>
      p.extension(attachment).toLowerCase().replaceFirst('.', '');

  static FileProblem? _againstEnding(HostLimits limits, String ending) {
    final (mostBytes: _, :endings) = limits;
    if (endings.isEmpty || endings.contains(ending)) return null;
    final taken = _kindsOf(endings);
    return taken.intersection(_kindsOf({ending})).isEmpty
        ? FileTypeRefused(taken)
        : FileFormatRefused(ending);
  }

  FileProblem? _against(HostLimits limits, Iterable<String> attachments) {
    final (:mostBytes, endings: _) = limits;
    for (final attachment in attachments) {
      if (!_drafts.isClean(attachment)) return OtherFileProblem.unclean;
      final problem = _againstEnding(limits, _endingOf(attachment));
      if (problem != null) return problem;
      final file = _drafts.fileOf(attachment);
      if (mostBytes != null &&
          file.existsSync() &&
          file.lengthSync() > mostBytes) {
        return FileTooLarge(mostBytes);
      }
    }
    return null;
  }

  static Set<MediaKind> _kindsOf(Set<String> endings) => {
    for (final ending in endings)
      if (_mimeTypeOf('.$ending') case final type)
        for (final kind in [MediaKind.image, MediaKind.video, MediaKind.audio])
          if (type.startsWith('${kind.name}/')) kind,
  };

  static String _mimeTypeOf(String name) =>
      lookupMimeType(name) ?? 'application/octet-stream';

  /// Moves [picked] files into the draft of [chat], without what they tell
  /// about the reader.
  Future<void> attach(String chat, List<ReceivedFile> picked) async {
    if (_isClosed) return deleteReceived(picked);
    final preparing = _Preparing(chat, picked.length);
    _preparing.add(preparing);
    _problems.remove(_session.fold(chat));
    notifyListeners();
    final limits = _limits;
    for (final (:file, :name) in picked) {
      final (:attachment, :problem) = await _prepare(
        preparing.chat,
        file,
        name,
        limits,
      );
      final isKept = await _session.isKept(preparing.chat);
      final isWanted = _preparing.contains(preparing);
      final to = _session.fold(preparing.chat);
      // One that cannot go out can be the only copy of a new photo, so the
      // reader decides about it.
      if (attachment != null && isWanted) {
        _drafts.add(
          _server,
          to,
          Draft(attachments: [attachment]),
          isKept: isKept,
        );
      } else if (attachment != null) {
        _drafts.delete(attachment);
      }
      if (!isWanted) continue;
      if (problem != null) _problems[to] = problem;
      if (--preparing.count == 0) _preparing.remove(preparing);
      notifyListeners();
    }
  }

  Future<({String? attachment, FileProblem? problem})> _prepare(
    String chat,
    File file,
    String? name,
    Future<HostLimits> limits,
  ) async {
    String? attachment;
    FileProblem? problem;
    try {
      attachment = await _drafts.attach(file, name: name);
      final named = await limits;
      final sending = _mayAsk(chat)
          ? await _askSendingTo(chat)
          : sendingTo(chat);
      problem = sending == .offered
          ? _against(named, [attachment])
          : NoFilesHere(sending);
    } on FileSystemException catch (error) {
      problem = error.osError?.errorCode == _diskIsFull
          ? OtherFileProblem.noRoom
          : OtherFileProblem.gone;
    }
    return (attachment: attachment, problem: problem);
  }

  /// Sends [draft] to [chat] as soon as its files are uploaded.
  void send(String chat, Draft draft, {required bool isKept}) {
    _drafts.send(_server, _session.fold(chat), draft, isKept: isKept);
    _problems.remove(_session.fold(chat));
    final earlier = [for (final message in _outgoing) message._settled.future];
    final message = Outgoing._(chat, draft, isKept: isKept);
    _outgoing.add(message);
    // It can wait behind others until the encryption has ended.
    if (_isEncrypted(message._readers)) {
      message._stop(const NoFilesHere(.encrypted));
    }
    notifyListeners();
    unawaited(_run(message, earlier));
  }

  /// Stops it at once. Its text and its files go back to the draft.
  void cancel(Outgoing message) => message._stop(null);

  Future<void> _run(Outgoing message, List<Future<void>> earlier) async {
    var isSent = false;
    FileProblem? problem;
    try {
      await Future.any([
        message._stopped.future,
        Future.wait(earlier).then((_) => _deliver(message)),
      ]);
      isSent = true;
    } on _Stopped catch (stopped) {
      problem = stopped.problem;
    } on UploadException catch (error) {
      problem = UploadFailed(error.failure);
    } finally {
      isSent ? _forget(message) : await _giveBack(message, problem);
      _outgoing.remove(message);
      message._settled.complete();
      notifyListeners();
    }
  }

  void _forget(Outgoing message) {
    message._files.forEach(_addresses.remove);
    try {
      _drafts.forget(_server, _session.fold(message._chat), message._files);
    } on FileSystemException {
      // The next start deletes them, since no draft has them any more.
    }
  }

  Future<void> _giveBack(Outgoing message, FileProblem? problem) async {
    // The chat can be encrypted since the reader sent it.
    final isKept = message._isKept && await _session.isKept(message._chat);
    final chat = _session.fold(message._chat);
    if (problem != null) _problems[chat] = problem;
    _drafts.giveBack(
      _server,
      chat,
      message._files,
      message._draft,
      isKept: isKept,
      comesLater: message._comesLater,
    );
    for (final later in to(chat).skipWhile((it) => it != message).skip(1)) {
      later._comesLater = true;
    }
  }

  Future<void> _deliver(Outgoing message) async {
    final attachments = message._draft.attachments;
    if (message._stopped.isCompleted) await message._stopped.future;
    await _ready(message);
    if (await check(attachments) case final problem?) throw _Stopped(problem);
    for (final (index, attachment) in attachments.indexed) {
      if (_addresses.containsKey(attachment)) continue;
      await _ready(message);
      _addresses[attachment] = await _upload(message, index);
    }
    await _ready(message);
    if (message._stopped.isCompleted) await message._stopped.future;
    _session.send(
      _session.say(
        message._chat,
        [
          if (message._draft.text.isNotEmpty) messageOf(message._draft.text),
          for (final attachment in attachments) _addresses[attachment]!,
        ].join(' '),
        answered: message._draft.answered,
      ),
    );
  }

  Future<String> _upload(Outgoing message, int index) async {
    final attachments = message._draft.attachments;
    final attachment = attachments[index];
    final host = _host;
    if (host == null) throw const UploadException(UploadFailure.refused);
    if (message._stopped.isCompleted) return await message._stopped.future;
    final upload = message._upload = Upload(
      _gate,
      host,
      _context,
      file: _drafts.fileOf(attachment),
      name: p.basename(attachment),
      mimeType: _mimeTypeOf(attachment),
      onProgress: (sent, total) => message._progress.value =
          (index + sent / total!) / attachments.length,
    );
    final UploadedFile uploaded;
    try {
      uploaded = await upload.run();
    } on UploadException catch (error) {
      if (error.failure == .wrongType) _refuse(_endingOf(attachment));
      rethrow;
    }
    final (:address, :isOnHost) = uploaded;
    if (message._stopped.isCompleted) return await message._stopped.future;
    if (isOnHost) return address;
    _drafts.delete(attachment);
    message._draft = Draft(
      text: '${message._draft.text} $address'.trimLeft(),
      answered: message._draft.answered,
      attachments: [
        for (final other in attachments)
          if (other != attachment) other,
      ],
    );
    throw const _Stopped(OtherFileProblem.elsewhere);
  }

  /// Waits until the chat takes messages and files.
  Future<void> _ready(Outgoing message) async {
    final changes = Listenable.merge([
      _session.state,
      _session.targets,
      _session.keys,
    ]);
    final isReady = Completer<void>();
    void look() {
      final sending = sendingTo(message._readers);
      if (isReady.isCompleted) return;
      if (sending == .encrypted ||
          sending == .keysBlocked ||
          _isConnected && sending == .needsLogin) {
        isReady.completeError(_Stopped(NoFilesHere(sending)));
      } else if (sending == .offered &&
          _mayAsk(message._readers) &&
          _takesMessages(message._chat)) {
        isReady.complete();
      }
    }

    changes.addListener(look);
    look();
    try {
      await isReady.future.timeout(
        patience,
        onTimeout: () {
          final sending = sendingTo(message._readers);
          throw _Stopped(
            _takesMessages(message._chat) && sending != .offered
                ? NoFilesHere(sending)
                : OtherFileProblem.notReady,
          );
        },
      );
    } finally {
      changes.removeListener(look);
    }
    final sending = await _askSendingTo(message._readers);
    if (sending != .offered) throw _Stopped(NoFilesHere(sending));
  }

  bool get _isConnected => _session.state.value.phase == .registered;

  bool _takesMessages(String chat) {
    if (!_isConnected) return false;
    if (!_session.isChannel(chat)) return true;
    return _session.targets.value.any(
      (target) =>
          _session.fold(target.name) == _session.fold(chat) &&
          target.memberCount > 0 &&
          target.mayWrite,
    );
  }

  void _onEvent(ObbyEvent event) {
    if (event case ObbyEventModelChanged(
      change: ModelChangeNickChanged(:final from, :final to) ||
          ModelChangeChannelRenamed(:final from, :final to),
    )) {
      for (final files in _preparing) {
        if (_session.fold(files.chat) == _session.fold(from)) files.chat = to;
      }
      for (final message in _outgoing) {
        if (_session.fold(message._chat) == _session.fold(from)) {
          message._chat = to;
        }
        message._draft = message._draft.renamed(
          _session.fold(from),
          to,
          _session.fold,
        );
      }
    } else if (event case ObbyEventEncryptionChanged(:final nick, :final state)
        when state is! EncryptionStateNone) {
      _stopEncrypted({_session.fold(nick)});
    }
  }

  void _onEncryptionRequest() =>
      _stopEncrypted(_session.encryptionRequests.value.keys.toSet());

  void _stopEncrypted(Set<CaseFolded> chats) {
    for (final message in _outgoing) {
      if (chats.contains(_session.fold(message._readers))) {
        message._stop(const NoFilesHere(.encrypted));
      }
    }
  }

  /// Stops what is on its way, and deletes every file that waits to be sent on
  /// this server.
  Future<void> deleteFiles() async {
    _preparing.clear();
    await _stopAll();
    _drafts.deleteFiles(_server);
  }

  /// Ends once nothing is on its way to [chat] any more.
  Future<void> stop(String chat) {
    _preparing.removeWhere(
      (files) => _session.fold(files.chat) == _session.fold(chat),
    );
    return _stop(to(chat));
  }

  Future<void> _stopAll() => _stop(_outgoing);

  Future<void> _stop(List<Outgoing> messages) => Future.wait([
    for (final message in messages) (message.._stop(null))._settled.future,
  ]);

  /// Ends once every message that was on its way is a draft again.
  Future<void> close() async {
    _isClosed = true;
    unawaited(_events.cancel());
    _session.encryptionRequests.removeListener(_onEncryptionRequest);
    _preparing.clear();
    await _stopAll();
    dispose();
  }
}
