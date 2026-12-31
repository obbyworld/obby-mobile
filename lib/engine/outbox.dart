import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:mime/mime.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/media/cleaning/clean_file.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/media_rules.dart';
import 'package:obby_mobile/data/settings/setting.dart';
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
  new _(this._chat, this._draft, {required this._isKept});

  String _chat;
  Draft _draft;
  late final List<String> _files = _draft.attachments;
  final bool _isKept;
  final _stopped = Completer<Never>();
  final _settled = Completer<void>();
  Upload? _upload;

  /// The names of its files.
  List<String> get names => _files.map(p.basename).toList();

  /// How much of all its files has left, from 0 to 1.
  ValueListenable<double> get progress => _progress;
  final ValueNotifier<double> _progress = ValueNotifier(0);

  /// Stops it at once. Its text and its files go back to the draft.
  void cancel() => _stop(null);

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
  bool _isRunning = false;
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

  /// Listen to the state and the targets of the session for changes.
  FileSending sendingTo(String chat) {
    final ClientState(:services, :me) = _session.state.value;
    if (_isEncrypted(chat)) return .encrypted;
    return switch (services) {
      Services(openFileHosts: [_, ...]) => .offered,
      // The engine asks for a token only over an encrypted connection.
      Services(fileHost: _?) when _endpoint.isSecure =>
        me.account == null ? .needsLogin : .offered,
      // The button stays where it is while the connection comes back.
      _
          when !_isConnected &&
              _endpoint.isSecure &&
              _values.of(Setting.fileHosts, server: _server).value.isNotEmpty =>
        .offered,
      _ => .notOffered,
    };
  }

  Endpoint get _endpoint => Endpoint.of(_values, _server, now: DateTime.now());

  bool _isEncrypted(String chat) => _session.targets.value.any(
    (target) =>
        _session.fold(target.name) == _session.fold(chat) &&
        target.encryption is! EncryptionStateNone,
  );

  FileHost? get _host => switch (_session.state.value.services) {
    Services(openFileHosts: [final address, ...]) => OpenHost(address),
    Services(fileHost: final address?) => TokenHost(
      address,
      () => _session.fileHostToken(address),
    ),
    _ => null,
  };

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

  /// What the host has against these files, as far as it tells before it gets
  /// them.
  Future<FileProblem?> check(Iterable<String> attachments) async {
    final host = _host;
    if (host == null) return null;
    final (:mostBytes, :endings) = await limitsOf(_gate, host, _context);
    for (final attachment in attachments) {
      final ending = p
          .extension(attachment)
          .toLowerCase()
          .replaceFirst('.', '');
      if (endings.isNotEmpty && !endings.contains(ending)) {
        final taken = _kindsOf(endings);
        return taken.intersection(_kindsOf({ending})).isEmpty
            ? FileTypeRefused(taken)
            : FileFormatRefused(ending);
      }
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
  /// about the reader. Where it takes none, it deletes them.
  Future<void> attach(String chat, List<PickedFile> picked) async {
    final sending = sendingTo(chat);
    if (_isClosed || sending != .offered) {
      deletePicked(picked);
      if (_isClosed) return;
      _problems[_session.fold(chat)] = NoFilesHere(sending);
      return notifyListeners();
    }
    final preparing = _Preparing(chat, picked.length);
    _preparing.add(preparing);
    _problems.remove(_session.fold(chat));
    notifyListeners();
    for (final (:file, :name) in picked) {
      final (:attachment, :problem) = await _prepare(file, name);
      final isKept = await _session.isKept(preparing.chat);
      final isWanted = _preparing.contains(preparing);
      final to = _session.fold(preparing.chat);
      if (attachment != null && isWanted && problem == null) {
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
    File file,
    String? name,
  ) async {
    String? attachment;
    FileProblem? problem;
    try {
      attachment = await _drafts.attach(file, name: name);
      problem = await check([attachment]);
    } on UncleanFile {
      problem = OtherFileProblem.unclean;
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
    _outgoing.add(Outgoing._(chat, draft, isKept: isKept));
    notifyListeners();
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_isRunning) return;
    _isRunning = true;
    while (_outgoing.isNotEmpty) {
      final message = _outgoing.first;
      message._stopped.future.ignore();
      try {
        await Future.any([message._stopped.future, _deliver(message)]);
        final files = message._files;
        _drafts.forget(_server, _session.fold(message._chat), files);
        files.forEach(_addresses.remove);
      } on _Stopped catch (stopped) {
        _giveBack(message, stopped.problem);
      } on UploadException catch (error) {
        _giveBack(message, UploadFailed(error.failure));
      }
      _outgoing.remove(message);
      message._settled.complete();
      notifyListeners();
    }
    _isRunning = false;
  }

  void _giveBack(Outgoing message, FileProblem? problem) {
    final chat = _session.fold(message._chat);
    if (problem != null) _problems[chat] = problem;
    _drafts.giveBack(
      _server,
      chat,
      message._files,
      message._draft,
      isKept: message._isKept,
    );
  }

  Future<void> _deliver(Outgoing message) async {
    final attachments = message._draft.attachments;
    await _ready(message);
    if (await check(attachments) case final problem?) throw _Stopped(problem);
    for (final (index, attachment) in attachments.indexed) {
      if (_addresses.containsKey(attachment)) continue;
      await _ready(message);
      _addresses[attachment] = await _upload(message, index);
    }
    await _ready(message);
    if (message._stopped.isCompleted) return;
    _session.send(
      _session.say(
        message._chat,
        [
          if (message._draft.text.isNotEmpty) message._draft.text,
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
    final (:address, :isOnHost) = await upload.run();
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
    final changes = Listenable.merge([_session.state, _session.targets]);
    final isReady = Completer<void>();
    void look() {
      final sending = sendingTo(message._chat);
      if (isReady.isCompleted) return;
      if (sending == .encrypted || _isConnected && sending == .needsLogin) {
        isReady.completeError(_Stopped(NoFilesHere(sending)));
      } else if (sending == .offered && _takesMessages(message._chat)) {
        isReady.complete();
      }
    }

    changes.addListener(look);
    look();
    try {
      await isReady.future.timeout(
        patience,
        onTimeout: () => throw _Stopped(
          _takesMessages(message._chat)
              ? NoFilesHere(sendingTo(message._chat))
              : OtherFileProblem.notReady,
        ),
      );
    } finally {
      changes.removeListener(look);
    }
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
      for (final message in to(nick)) {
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

  Future<void> _stopAll() => Future.wait([
    for (final message in _outgoing) (message..cancel())._settled.future,
  ]);

  /// Ends once every message that was on its way is a draft again.
  Future<void> close() async {
    _isClosed = true;
    unawaited(_events.cancel());
    _preparing.clear();
    await _stopAll();
    dispose();
  }
}
