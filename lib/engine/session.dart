import 'dart:async';
import 'dart:io' show File, FileSystemException, InternetAddress;
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:obby_client/obby_client.dart' hide Secret;
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/in_order.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/live_target.dart';
import 'package:obby_mobile/engine/live_value.dart';
import 'package:obby_mobile/engine/outbox.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/engine/transport/login.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

/// The name of a channel or a person as [server] compares it. This needs no
/// connection, so the first frame can find what we saved for a chat.
CaseFolded foldName(ValueStore values, String server, String name) =>
    ObbyClient.fold(
      name,
      casemapping: values.of(Setting.casemapping, server: server).value,
    );

/// A change of encryption that the reader asked for, and whether the disk
/// refused it.
typedef EncryptionRequest = ({Command command, bool isRefused});

/// One server, as the screens see it.
final class Session {
  new(
    this.server,
    this._call, {
    required this._values,
    required this._secrets,
    required this._drafts,
    required this._disk,
    required this._memory,
    required this._gate,
  });

  final String server;
  final void Function(WorkerCall call) _call;
  final ValueStore _values;
  final SecretStore _secrets;
  final Drafts _drafts;
  final HistoryStore _disk;
  final HistoryStore _memory;
  final Gate _gate;

  /// The messages with files.
  late final Outbox outbox = Outbox(this, _values, _drafts, _gate);

  /// How far the connection is, who we are and what the server can do. Without
  /// frames, as in the background, it stands still, while [events] go on.
  late final ValueListenable<ClientState> state = _state;

  /// Every channel and private chat, with its unread counts. In the background
  /// it stands still, as [state] does.
  late final ValueListenable<List<TargetSummary>> targets = _targets;

  /// Why we are not connected, or null.
  ValueListenable<LinkProblem?> get problem => _problem;

  /// Where the server is while we are connected to it, so it knows ours too.
  InternetAddress? get address => _address;
  InternetAddress? _address;

  /// Whether private messages can be sent, and why not.
  ValueListenable<KeysStatus> get keys => _keys.status;

  /// What the reader asked for to encrypt a chat, by that chat, until the
  /// engine has it. The disk can refuse it. No text goes to such a chat, since
  /// the reader expects it to be encrypted.
  ValueListenable<Map<CaseFolded, EncryptionRequest>> get encryptionRequests =>
      _encryptionRequests;
  final ValueNotifier<Map<CaseFolded, EncryptionRequest>> _encryptionRequests =
      ValueNotifier(const {});

  /// Everything the engine reports, together for each input. Use it for what
  /// happens once, such as a refusal. What a server says about an account comes
  /// only as the answer to [send].
  Stream<List<ObbyEvent>> get events => _events.stream;

  /// The name of the chat, for each message that we send.
  Stream<String> get sent => _sent.stream;
  final _sent = StreamController<String>.broadcast();

  /// How often the reader deleted messages. What was read before may be gone.
  ValueListenable<int> get clearings => _clearings;
  final ValueNotifier<int> _clearings = ValueNotifier(0);

  /// How often our stay on the server ended for good, so that whatever comes
  /// next is a new one: under another login, at another address or never.
  ValueListenable<int> get departures => _departures;
  final ValueNotifier<int> _departures = ValueNotifier(0);

  void onHistoryCleared() {
    _clearings.value++;
    _changes.add((chat: keyOf(''), added: const [], edited: const []));
  }

  /// What was saved in any chat, for counts over all of them.
  Stream<ChatChanges> get changes => _changes.stream;

  late final LiveValue<ClientState> _state = LiveValue(
    _notConnected,
    () => _read(_stateOf),
  );
  late final LiveValue<List<TargetSummary>> _targets = LiveValue(
    const [],
    () => _read(_targetsOf),
  )..addListener(_onTargets);
  final Map<String, LiveTarget> _targetByName = {};
  final ValueNotifier<LinkProblem?> _problem = ValueNotifier(null);
  late final _keys = EncryptionKeys(server, _values, _secrets);
  late final LiveValues<List<Member>> _members = LiveValues(
    const [],
    (channel) => _read(_membersOf(channel)),
    areLarge: true,
  );

  /// By the channel and the nick, with a space between them.
  late final LiveValues<MemberDetails?> _details = LiveValues(null, (both) {
    final [channel, ...nick] = both.split(' ');
    return _read(_detailsOf(channel, nick.join(' ')));
  });
  late final LiveValues<Person?> _people = LiveValues(null, (nick) async {
    final person = await _read(_personOf(nick));
    _learnAddress(nick, person?.username, person?.host);
    return person;
  });

  /// Where whoever used a nick last came from. It stays when they leave, since
  /// their reactions do too.
  final Map<CaseFolded, ({String? username, String host})> _addresses = {};
  final _events = StreamController<List<ObbyEvent>>.broadcast();
  final _changes = StreamController<ChatChanges>.broadcast();

  /// An id for a command that has one. It never comes twice, since a message
  /// that failed keeps its id on the disk.
  static int newId() =>
      _lastId = max(_lastId + 1, DateTime.now().microsecondsSinceEpoch);
  static int _lastId = 0;

  /// Reading the passwords takes a moment, and all calls stay in order.
  Future<void> _calls = Future.value();
  bool _isClosed = false;

  /// Every engine the worker made for us. Only the last one still counts, but
  /// any of them can bring the last change of the encryption keys.
  final List<int> _engines = [];
  NetworkKey? _network;
  late Endpoint _endpoint;

  /// The login that the reader gave us, until the server took it and the key
  /// store has its password.
  ({String account, Secret password, bool takesHistory})? _newLogin;

  /// The same for a token. Only the server knows its account, so we first come
  /// without our channels.
  ProviderToken? _newToken;

  /// The server took the new login, and the key store does not have it yet.
  bool _isTaken = false;

  /// We are only here to set a new password, as a guest in no channel.
  bool _isRecovering = false;

  /// What we sent and may have to save, once the server took it.
  final Map<CaseFolded, Secret> _channelKeys = {};
  Secret? _newPassword;
  Secret? _unverifiedPassword;

  /// What we asked about an account on this connection, and the nick we had.
  ({Command command, String nick})? _accountRequest;
  Future<void> _savingSecrets = Future.value();

  /// What the server asked for with `sts` on this connection.
  int? _stsPort;
  int? _stsDurationS;

  static const _notConnected = ClientState(
    phase: ConnectionPhase.disconnected,
    can: Abilities(reply: false, react: false, unreact: false, delete: false),
    me: LocalUser(nick: '', modes: '', metadata: {}),
    caps: [],
    confirmsCommands: false,
    extendedBans: ExtendedBans(),
    isupport: {},
    bouncerNetworks: [],
    offeredModes: [],
    commands: [],
    bots: [],
    watched: [],
    services: Services(openFileHosts: [], tokenServices: {}),
  );

  /// Shows in [events] what the engine or the server refuses, and in
  /// [encryptionRequests] when the disk does not let us encrypt. A command that
  /// names no chat belongs to the [chat] where the reader gave it.
  void send(Command command, {String chat = ''}) {
    if (_isClosed) return;
    if (command case CommandSend(:final target)) _sent.add(target);
    if (command case CommandJoin(:final channel, :final key)) {
      if (key != null && !maySendSecrets(_values, server)) {
        // The server then asks for the key, and the form for it asks first.
        return send(CommandJoin(channel: channel));
      }
      _channelKeys.remove(fold(channel));
      if (key != null) _channelKeys[fold(channel)] = Secret(key);
    } else if (command
        case CommandRegister(registration: Registration(:final password)) ||
            CommandSetPassword(:final password)) {
      _newPassword = Secret(password);
    }
    if (command
        case CommandRegister() ||
            CommandVerify() ||
            CommandRequestRecovery() ||
            CommandConfirmRecovery() ||
            CommandSetPassword()) {
      _accountRequest = (command: command, nick: state.value.me.nick);
    }
    final about = fold(command is CommandEncryption ? command.nick : chat);
    if (command is CommandEncryption) _forgetRequest(about);
    if (_encrypts(command)) {
      _setRequest(about, (command: command, isRefused: false));
      _inOrder(() => _sendOnceNoted(command));
    } else {
      _post(Send(server, command));
    }
  }

  static bool _encrypts(Command command) => switch (command) {
    CommandResetEncryptionIdentity() ||
    CommandEncryption(
      action: EncryptionActionStart() ||
          EncryptionActionAccept() ||
          EncryptionActionTrustNewKey(),
    ) => true,
    _ => false,
  };

  Future<void> _sendOnceNoted(Command command) async {
    var isRefused = false;
    try {
      if (!await _keys.expectChange()) {
        isRefused = true;
        return;
      }
      _call(Send(server, command));
      await _answer((done) => _call(Read(server, done, _safetyNumberOf)));
      _keys.onCommandDone();
    } finally {
      // The chat can have another name by now.
      _encryptionRequests.value = {
        for (final MapEntry(key: chat, value: request)
            in _encryptionRequests.value.entries)
          if (!identical(request.command, command))
            chat: request
          else if (isRefused)
            chat: (command: command, isRefused: true),
      };
    }
  }

  void _setRequest(CaseFolded chat, EncryptionRequest request) =>
      _encryptionRequests.value = {..._encryptionRequests.value, chat: request};

  void _forgetRequest(CaseFolded chat) {
    if (!_encryptionRequests.value.containsKey(chat)) return;
    _encryptionRequests.value = {..._encryptionRequests.value}..remove(chat);
  }

  /// Asks once more for what the disk refused in the chat with [nick].
  void encryptAgain(String nick) {
    if (_encryptionRequests.value[fold(nick)] case final request?) {
      send(switch (request.command) {
        CommandEncryption(:final action) => CommandEncryption(
          nick: nick,
          action: action,
        ),
        final command => command,
      }, chat: nick);
    }
  }

  /// Lets texts go to [nick] as they are again.
  void giveUpEncrypting(String nick) => _forgetRequest(fold(nick));

  /// Whether the answer to a form can still come. It does not say what we
  /// asked, so it would also count for the next request.
  bool awaitsAnswer = false;

  /// Whether the server told us all that we missed before this connection.
  ValueListenable<bool> get isCaughtUp => _isCaughtUp;
  final ValueNotifier<bool> _isCaughtUp = ValueNotifier(false);

  /// Turns the server on and connects now, with the settings as they are now.
  void connect() => _connect();

  /// Takes the settings that the reader changed. They count from now on, and
  /// the saved chats move here from [historyFrom].
  void useSettings({NetworkKey? historyFrom}) {
    // What the reader gave us for another address stays there.
    final hasMoved = _network?.address != networkOf(_values, server).address;
    if (hasMoved) {
      _departures.value++;
      _newPassword = _unverifiedPassword = null;
      _channelKeys.clear();
    }
    if (hasMoved || !_isTaken) _dropNewLogin();
    _isRecovering = false;
    _of(Setting.isEnabled).value
        ? _connect(historyFrom: historyFrom)
        : setUp(historyFrom: historyFrom);
  }

  void _dropNewLogin() {
    _newLogin = null;
    _newToken = null;
    _isTaken = _isPasswordUnsaved.value = false;
  }

  void _connect({NetworkKey? historyFrom}) {
    _of(Setting.isEnabled).value = true;
    setUp(historyFrom: historyFrom);
    _inOrder(() {
      if (_problem.value is! PasswordMissing) _call(Connect(server));
    });
  }

  /// Ends once every secret that changed until now is in the key store, or was
  /// refused.
  Future<void> get savedSecrets => _savingSecrets;

  /// Whether nobody on the way can read what we send now, or null while there
  /// is no link. The settings and the server can ask for another one before it
  /// opens.
  bool? get isEncrypted => _isEncrypted;
  bool? _isEncrypted;

  bool get isOperator => state.value.me.modes.contains('o');

  /// Whether we log in with the token of a provider.
  bool get usesToken => _newToken != null || _of(Setting.usesToken).value;

  /// Whose password we use now, or an empty name for a guest.
  String get account => _newLogin?.account ?? _of(Setting.account).value;

  /// Whether a new login takes the saved chats along.
  bool get takesHistory => _newLogin?.takesHistory ?? false;

  /// Whether the server took a login that the key store refused. We have it
  /// until the app ends.
  ValueListenable<bool> get isPasswordUnsaved => _isPasswordUnsaved;
  final ValueNotifier<bool> _isPasswordUnsaved = ValueNotifier(false);

  void savePasswordAgain() {
    if (_newToken case final token?) return _saveToken(token);
    if (_newLogin case final login?) _savePassword(login.password);
  }

  /// Connects with another login. The saved one stays until the server took
  /// this one, and so do the chats when it [takesHistory].
  void logIn({
    required String account,
    required String password,
    bool takesHistory = false,
  }) {
    _dropNewLogin();
    _newLogin = (
      account: account,
      password: Secret(password),
      takesHistory: takesHistory,
    );
    _isRecovering = false;
    _connectAnew();
  }

  /// Connects with a token of a provider. The saved login stays until the
  /// server took it.
  void signIn(ProviderToken token) {
    _dropNewLogin();
    _newToken = token;
    _isRecovering = false;
    _connectAnew();
  }

  void goOnAsGuest() {
    _of(Setting.account).value = '';
    _of(Setting.usesToken).value = false;
    _dropNewLogin();
    _isRecovering = false;
    _connectAnew();
  }

  /// Connects for a new password. The server only takes the code from somebody
  /// it let in, so we come as a guest, and into no channel, where others would
  /// see the guest.
  void recover() {
    _isRecovering = true;
    _connectAnew();
  }

  /// Goes back to the saved login after a new one or [recover] was given up. A
  /// guest whose login failed stays away, since only the reader can choose to
  /// be seen as a guest. A login that the server took is not new any more.
  void giveUpLogin() {
    final hasSaved = _of(Setting.account).value.isNotEmpty;
    final hasNew = !_isTaken && (_newLogin != null || _newToken != null);
    if (!_isRecovering && (!hasNew || !hasSaved)) return;
    _isRecovering = false;
    if (hasNew && hasSaved) _dropNewLogin();
    _connectAnew();
  }

  /// What the engine before still reports is about another login.
  void _connectAnew() {
    _departures.value++;
    _startEngine();
    _network = null;
    connect();
  }

  /// The one before no longer tells us about its link.
  void _startEngine() {
    _engines.add(newId());
    _isEncrypted = null;
  }

  /// Leaves the server and stays away until [connect].
  void disconnect() {
    _departures.value++;
    _of(Setting.isEnabled).value = false;
    send(_quit);
  }

  CommandQuit get _quit {
    final message = _values.of(Setting.quitMessage).value;
    return CommandQuit(reason: message.isEmpty ? null : message);
  }

  /// Trusts this one certificate for this server, and connects.
  void accept(UntrustedCertificate certificate) {
    _of(Setting.acceptedCertificate).value = certificate.id;
    _isRecovering = false;
    connect();
  }

  /// One of the [targets], for whoever shows a single chat.
  ValueListenable<TargetSummary?> targetOf(String name) =>
      _targetByName[name] ??= LiveTarget(_targetsByKey()[fold(name)]);

  /// Everyone in a channel.
  ValueListenable<List<Member>> membersOf(String channel) =>
      _members[fold(channel)];

  /// Somebody in a channel and what we may do with them there, or null.
  ValueListenable<MemberDetails?> detailsOf(String channel, String nick) =>
      _details[fold('$channel $nick')];

  /// Everyone in a channel right now.
  Future<List<Member>> readMembers(String channel) async =>
      await _read(_membersOf(channel)) ?? const [];

  /// What the engine knows of a channel right now. [targetOf] follows with the
  /// next frame.
  Future<TargetSummary?> readTarget(String name) async {
    final targets = await _read(_targetsOf);
    return targets?.where((it) => fold(it.name) == fold(name)).firstOrNull;
  }

  /// The bots that the engine knows right now, or null when nobody can tell.
  Future<List<Bot>?> readBots() async => (await _read(_stateOf))?.bots;

  /// The same for the connection. [state] follows with the next frame.
  Future<ClientState?> readState() => _read(_stateOf);

  /// Someone the server told us about, in our channels or not, or null.
  ValueListenable<Person?> personOf(String nick) => _people[fold(nick)];

  /// The same right now. [personOf] follows with the next frame.
  Future<Person?> readPerson(String nick) => _read(_personOf(nick));

  List<String> get _ignored => _values.of(Setting.ignoreList).value;

  /// Whether the reader wants to hear nothing of whoever this is.
  bool isIgnored(String nick, {String? username, String? host}) {
    final by = (_ignored, _of(Setting.casemapping).value);
    if (by != _knownBy || _known.length > _mostKnown) _known.clear();
    _knownBy = by;
    return _known[(nick, username, host)] ??= _ignored.any(
      (mask) => matches(mask, nick, username: username, host: host),
    );
  }

  /// A chat asks for each of its messages whenever something in it changes, and
  /// the answer stays the same until the list does.
  final Map<(String, String?, String?), bool> _known = {};
  (List<String>, String)? _knownBy;
  static const _mostKnown = 10000;

  /// The same with the address that [nick] has now, as far as we know it.
  /// [hostsOf] tells when we know more.
  bool ignores(String nick) {
    final known = _addresses[fold(nick)];
    return isIgnored(nick, username: known?.username, host: known?.host);
  }

  Listenable hostsOf(Iterable<String> nicks) => Listenable.merge([
    if (_ignored.any((mask) => !mask.endsWith('!*@*')))
      for (final nick in nicks) personOf(nick),
  ]);

  CaseFolded fold(String name) => foldName(_values, server, name);

  /// Whether [mask] is about this person. An address that we do not know only
  /// matches a mask for all of them.
  bool matches(String mask, String nick, {String? username, String? host}) =>
      ObbyClient.matchesMask(
        mask,
        nick,
        username: username,
        host: host,
        casemapping: _of(Setting.casemapping).value,
      );

  /// Whether [word] stands alone in [text].
  bool mentions(String text, String word) => ObbyClient.mentions(
    text,
    word,
    casemapping: _of(Setting.casemapping).value,
  );

  bool isChannel(String name) =>
      name.isNotEmpty && _of(Setting.channelPrefixes).value.contains(name[0]);

  /// The number others compare to be sure they encrypt with us, or null before
  /// the first encrypted chat.
  Future<String?> safetyNumber() => _read(_safetyNumberOf);

  /// Encrypts [file] into another one, and returns what opens that, or null
  /// when the disk does not let us.
  Future<({String key, String nonce})?> encryptFile(
    File file, {
    required File into,
  }) => _read(_encrypt(file.path, into.path));

  /// Whether a text to [target], such as a draft, may reach the disk. Ask each
  /// time, since the answer changes.
  Future<bool> isKept(String target) async =>
      _values.of(Setting.keepHistory).value &&
      (await _read(_mayKeep(target)) ?? false);

  /// Leaves nothing on the disk of a private chat that the reader closed,
  /// unless something of it is saved.
  Future<void> forgetClosedChat(CaseFolded chat) async {
    await outbox.stop(chat);
    await finishSaving();
    await ifReadable(
      forgetChat(
        server,
        keyOf(chat),
        disk: _disk,
        drafts: _drafts,
        values: _values,
      ),
    );
  }

  /// Shows the chat with [nick] again after [forgetClosedChat].
  Future<void> reopenChat(String nick) async {
    await _answerTo<Object>((done) => Reopen(server, nick, done));
    if (!_isClosed) _targets.markStale();
  }

  Future<void> forgetClosedChats() => [
    for (final chat in _values.chatsOf(server))
      if (_values.of(Setting.closedAtMs, server: server, chat: chat).value > 0)
        forgetClosedChat(chat),
  ].wait;

  /// What was said in a chat. It costs nothing until something is read.
  ChatTimeline timelineOf(String chat) => ChatTimeline(
    disk: _disk,
    memory: _memory,
    key: () => keyOf(chat),
    casemapping: () => _of(Setting.casemapping).value,
    changes: _changes.stream,
    ask: (range, limit) => _ask(chat, range, limit),
  );

  Future<ObbyEvent> _ask(String chat, HistoryRange range, int limit) async {
    final id = newId();
    final command = CommandHistory(
      id: id,
      target: chat,
      range: range,
      limit: limit,
    );
    return await _answerTo<ObbyEvent>(
          (answer) => Ask(server, answer, command),
        ) ??
        ObbyEventHistoryFailed(
          id: id,
          target: chat,
          reason: const SendFailureUnanswered(),
        );
  }

  /// The name of this chat in the search over all saved chats.
  ChatKey keyOf(String chat) =>
      (network: networkOf(_values, server), target: fold(chat));

  /// Finds what was said, newest first: in one chat by its [keyOf], on one
  /// server by the network in it, or everywhere. Pass the last page's `next`
  /// for more.
  Future<SearchPage> search(
    HistorySearch search, {
    MessagePlace? from,
    int limit = 50,
  }) async {
    final (:hits, :next) = await searchBoth(
      _memory,
      _disk,
      search,
      from: from,
      limit: limit,
    );
    return (
      hits: [
        for (final hit in hits)
          if (hit.message.message case final message
              when message.own ||
                  !isIgnored(
                    message.sender,
                    username: message.username,
                    host: message.host,
                  ))
            hit,
      ],
      next: next,
    );
  }

  void handle(WorkerReport report) {
    if (report case Happened(:final engine, :final events)
        when _engines.contains(engine)) {
      for (final change in events.whereType<ObbyEventKeysChanged>()) {
        _keys.change(change.saved);
      }
    }
    if (report.engine != _engines.lastOrNull) return;
    switch (report) {
      case Happened(:final events):
        final heard = events.where(_isExpected).toList()..forEach(_onEvent);
        _events.add(heard);
      case KeysLoaded():
        _keys.onLoaded();
      case HistorySaved(:final changes):
        changes.forEach(_changes.add);
      case LinkChanged(:final problem, :final address, :final isSecure):
        _address = address;
        _isEncrypted = isSecure;
        _isCaughtUp.value = false;
        _problem.value =
            problem ??
            switch (_problem.value) {
              null ||
              Unreachable() ||
              BadAddress() ||
              UntrustedCertificate() ||
              LoginStepNeeded() => null,
              // The end of the link does not solve these.
              final PasswordMissing unsolved => unsolved,
              final NetworkGone unsolved => unsolved,
              final LoginFailed unsolved => unsolved,
            };
        _markAllStale();
        _extendPolicy();
        _stsDurationS = null;
        _accountRequest = null;
    }
  }

  /// A server can say at any time that an account is ours. Only the answer to
  /// our own question counts, and only once.
  bool _isExpected(ObbyEvent event) {
    if (event is! ObbyEventAccount) return true;
    final isAnswer = switch ((_accountRequest?.command, event.update)) {
      (
        CommandRegister(registration: Registration(:final account)),
        AccountUpdateRegistered(account: final answered) ||
            AccountUpdateVerificationRequired(account: final answered),
      ) =>
        fold(account ?? _accountRequest!.nick) == fold(answered),
      (
        CommandVerify(:final account),
        AccountUpdateVerified(account: final answered),
      ) =>
        fold(account) == fold(answered),
      (CommandRequestRecovery(), AccountUpdateRecoveryCodeSent()) ||
      (CommandConfirmRecovery(), AccountUpdateRecoveryVerified()) ||
      (CommandSetPassword(), AccountUpdatePasswordChanged()) => true,
      _ => false,
    };
    if (isAnswer) _accountRequest = null;
    return isAnswer;
  }

  /// Ends once all that the server has said until now is saved.
  Future<void> finishSaving() =>
      _answerTo<Object>((done) => FinishSaving(server, done));

  /// Leaves the server, and ends once all of it is saved.
  Future<void> close() async {
    _departures.value++;
    await outbox.close();
    final left = _answerTo<Object>((done) => Remove(server, _quit, done));
    _isClosed = true;
    await left;
    await _savingSecrets;
    await _keys.close();
    _encryptionRequests.dispose();
    _state.dispose();
    _targets.dispose();
    for (final target in _targetByName.values) {
      target.dispose();
    }
    _problem.dispose();
    _isCaughtUp.dispose();
    _isPasswordUnsaved.dispose();
    _clearings.dispose();
    _departures.dispose();
    _members.dispose();
    _details.dispose();
    _people.dispose();
    unawaited(_events.close());
    unawaited(_changes.close());
    unawaited(_sent.close());
  }

  ValueNotifier<T> _of<T extends Object>(Setting<T> setting) =>
      _values.of(setting, server: server);

  void _inOrder(FutureOr<void> Function() act) {
    if (!_isClosed) _calls = inOrder(_calls, act);
  }

  void _post(WorkerCall call) => _inOrder(() => _call(call));

  /// Takes the settings as they are now, for the next connection. The saved
  /// chats of [historyFrom] move there.
  void setUp({NetworkKey? historyFrom}) => _inOrder(() async {
    await _savingSecrets;
    final newLogin = _isRecovering ? null : _newLogin;
    final newToken = _isRecovering ? null : _newToken;
    final account = _isRecovering || newToken != null && !_isTaken
        ? ''
        : newLogin?.account;
    final (:config, :problem) = await loginOf(
      server,
      _values,
      _secrets,
      account: account,
      password: newLogin?.password,
      token: newToken,
    );
    final keys = await _keys.load();
    // The bouncer stays in the channels of its networks by itself.
    final channels =
        account == '' || _of(Setting.bouncerNetwork).value.isNotEmpty
        ? const <String, String?>{}
        : await channelsOf(server, _values, _secrets);
    final saved = networkOf(_values, server);
    final network = (
      address: saved.address,
      login: account ?? saved.login,
      bouncerNetwork: saved.bouncerNetwork,
    );
    final isLoginKnown = network == saved;
    if (network != _network) {
      _departures.value++;
      _network = network;
      _startEngine();
      _stsPort = _stsDurationS = null;
    }
    _endpoint = Endpoint.of(_values, server, now: DateTime.now());
    _problem.value = problem == null ? null : PasswordMissing(problem);
    _call(
      SetUp(
        server: server,
        engine: _engines.last,
        network: network,
        isLoginKnown: isLoginKnown,
        historyFrom: isLoginKnown
            ? historyFrom ?? guestBefore(_values, server)
            : takesHistory
            ? saved
            : null,
        endpoint: _endpoint,
        config: config,
        channels: channels,
        casemapping: _of(Setting.casemapping).value,
        channelPrefixes: _of(Setting.channelPrefixes).value,
        encryptionKeys: keys,
      ),
    );
    _markAllStale();
  });

  /// Tries again what the key store refused.
  void retryKeys() {
    if (keys.value == .unavailable) setUp();
    _keys.retry();
  }

  void _onEvent(ObbyEvent event) {
    switch (event) {
      case ObbyEventKeysRejected(:final reason):
        _keys.onRejected(reason);
      case ObbyEventLoggedIn(:final account):
        _problem.value = null;
        _state.markStale();
        if (_newToken case final token? when !_isTaken && !_isRecovering) {
          _onToken(account, token);
        }
      case ObbyEventLoginStep(:final step):
        _problem.value = LoginStepNeeded(step);
        _state.markStale();
      case ObbyEventSaslFailed(:final reason):
        _problem.value = LoginFailed(reason);
      case ObbyEventStsPolicy(:final port, :final durationS):
        _stsPort = port ?? _stsPort;
        if (port != null) _endpoint = _endpoint.encryptedAt(port);
        _stsDurationS = durationS ?? _stsDurationS;
        _extendPolicy();
      case ObbyEventIsupportToken(:final token, :final value):
        _keepNameRule(token, value);
        _details.markAllStale();
        _state.markStale();
        _targets.markStale();
      case ObbyEventAccount(:final update):
        _onAccount(update);
      case ObbyEventModelChanged(:final change):
        _onChange(change);
      case ObbyEventTypingChanged() ||
          ObbyEventHistoryPage() ||
          ObbyEventEncryptionChanged():
        _targets.markStale();
      case ObbyEventEventsLost():
        _markAllStale();
      case ObbyEventCaughtUp():
        _isCaughtUp.value = true;
      case ObbyEventRegistered():
        awaitsAnswer = _isCaughtUp.value = false;
        _onLetIn();
        _state.markStale();
      case ObbyEventCapabilitiesAcknowledged() ||
          ObbyEventLoggedOut() ||
          ObbyEventAllowedCommandsChanged() ||
          ObbyEventBotsChanged() ||
          ObbyEventServicesChanged() ||
          ObbyEventVoice() ||
          ObbyEventCallEnded() ||
          ObbyEventPresenceChanged() ||
          ObbyEventNamedModesOffered() ||
          ObbyEventBouncerNetworkRemoved() ||
          ObbyEventBouncerNetworkChanged() ||
          ObbyEventPersistenceChanged():
        _state.markStale();
      case ObbyEventServerReply(command: 'BOUNCER', code: 'INVALID_NETID')
          when _of(Setting.bouncerNetwork).value.isNotEmpty:
        disconnect();
        _problem.value = const NetworkGone();
      case ObbyEventServerReply(:final severity, :final command):
        if (severity == .fail && _setsPassword.contains(command)) {
          _newPassword = null;
        }
        _state.markStale();
      case ObbyEventCommandRefused(:final command):
        if (_setsPassword.contains(command)) _newPassword = null;
      case ObbyEventTwoFactor() ||
          ObbyEventNickInUse() ||
          ObbyEventLinkDead() ||
          ObbyEventReconnectAfter() ||
          ObbyEventAuthToken() ||
          ObbyEventPushRegistered() ||
          ObbyEventPushUnregistered() ||
          ObbyEventCallOfferNeeded() ||
          ObbyEventSendConfirmed() ||
          ObbyEventSendFailed() ||
          ObbyEventHistoryFailed() ||
          ObbyEventHistoryGap() ||
          ObbyEventMasksListed() ||
          ObbyEventChannelsListed() ||
          ObbyEventChannelListFailed() ||
          ObbyEventMessageOfTheDay() ||
          ObbyEventInviteLinks() ||
          ObbyEventInvited() ||
          ObbyEventLineRefused() ||
          ObbyEventKeysChanged() ||
          ObbyEventMessageWithheld() ||
          ObbyEventRawLine() ||
          ObbyEventTagMessage():
    }
  }

  void _onChange(ModelChange change) {
    switch (change) {
      case ModelChangeMessageAdded(:final message) ||
          ModelChangeMessageReplaced(:final message):
        _learnAddressOf(message);
        _targets.markStale();
      case ModelChangeChannelTopicChanged() ||
          ModelChangeChannelModesChanged() ||
          ModelChangeConversationForgotten() ||
          ModelChangeReadMarkerMoved():
        _targets.markStale();
      case ModelChangeChannelJoined(:final channel):
        _onJoined(channel);
        _details.markAllStale();
        _members.markStale(fold(channel));
        _targets.markStale();
      case ModelChangeChannelParted(:final channel, :final why):
        // A refused channel may let us in again, so it stays on the list.
        if (why is! PartedRefused) _onLeft(channel);
        _details.markAllStale();
        _members.markStale(fold(channel));
        _targets.markStale();
      case ModelChangeMemberChanged(:final channel, :final member):
        _details.markAllStale();
        _members.markStale(fold(channel));
        _people.markStale(fold(member.person.nick));
        _targets.markStale();
      case ModelChangeMemberLeft(:final channel, :final nick):
        _details.markAllStale();
        _members.markStale(fold(channel));
        _people.markStale(fold(nick));
        _targets.markStale();
      case ModelChangeMembersReset(:final channel):
        _details.markAllStale();
        _members.markStale(fold(channel));
        _people.markAllStale();
        _targets.markStale();
      case ModelChangePersonChanged(person: Person(:final nick)):
        _onPersonChanged(fold(nick));
      case ModelChangeMetadataChanged(:final target):
        _members.markAllStale();
        _onPersonChanged(fold(target));
      case ModelChangeNickChanged(:final from, :final to):
        _details.markAllStale();
        _members.markAllStale();
        renameChat(_values, _drafts, server, from, to, fold: fold);
        if (_encryptionRequests.value[fold(from)] case final request?) {
          _forgetRequest(fold(from));
          _setRequest(fold(to), request);
        }
        _onPersonChanged(fold(from));
        _onPersonChanged(fold(to));
      case ModelChangeChannelRenamed(:final from, :final to):
        renameChannel(_values, _drafts, server, from, to, fold: fold);
        _moveChannelKey(fold(from), fold(to));
        _targets.markStale();
      case ModelChangeOurModesChanged():
        _details.markAllStale();
        _state.markStale();
        _targets.markStale();
      case ModelChangeMessageEdited(
        edit: MessageEditReact(:final by, :final username, :final host),
      ):
        _learnAddress(by, username, host);
      case ModelChangeMessageEdited() || ModelChangeWhoisReceived():
    }
  }

  void _learnAddress(
    String nick,
    String? username,
    String? host, {
    bool isOld = false,
  }) {
    if (host == null || isOld && _addresses.containsKey(fold(nick))) return;
    _addresses[fold(nick)] = (username: username, host: host);
  }

  void _learnAddressOf(ChatMessage message) {
    final ChatMessage(:sender, :username, :host, :kind, :historical) = message;
    for (final nick in [
      sender,
      if (kind case MessageKindNick(:final newNick)) newNick,
    ]) {
      _learnAddress(nick, username, host, isOld: historical);
    }
  }

  void _onTargets() {
    final targets = _targetsByKey();
    for (final MapEntry(key: name, value: target) in targets.entries) {
      _learnAddress(name, target.person?.username, target.person?.host);
    }
    for (final MapEntry(key: name, value: target) in _targetByName.entries) {
      target.value = targets[fold(name)];
    }
  }

  Map<CaseFolded, TargetSummary> _targetsByKey() => {
    for (final target in _targets.value) fold(target.name): target,
  };

  void _onPersonChanged(CaseFolded nick) {
    _people.markStale(nick);
    _state.markStale();
    _targets.markStale();
  }

  void _markAllStale() {
    _people.markAllStale();
    _members.markAllStale();
    _details.markAllStale();
    _state.markStale();
    _targets.markStale();
  }

  void _keepNameRule(String token, String? value) {
    final setting = switch (token) {
      'CASEMAPPING' => Setting.casemapping,
      'CHANTYPES' => Setting.channelPrefixes,
      _ => null,
    };
    if (setting != null) _of(setting).value = value ?? setting.initial;
  }

  /// A policy counts from the last moment we were connected.
  void _extendPolicy() {
    final durationS = _stsDurationS;
    if (durationS == null || _of(Setting.isSecure).value) return;
    _of(Setting.stsHost).value = _endpoint.host;
    final until = DateTime.now().add(Duration(seconds: durationS));
    if (_stsPort case final port?) _of(Setting.stsPort).value = port;
    _of(Setting.stsUntilMs).value = until.millisecondsSinceEpoch;
  }

  void _onToken(String account, ProviderToken token) {
    _of(Setting.tokenIssuer).value = token.issuer;
    _of(Setting.tokenClientId).value = token.clientId;
    _of(Setting.tokenScopes).value = token.scopes;
    _of(Setting.tokenProvider).value = token.provider;
    _of(Setting.account).value = account;
    _changeLoginKind(usesToken: true);
    _saveToken(token);
    connect();
  }

  void _saveToken(ProviderToken token) => _saveLogin(.oauthToken, token.secret);

  /// Keeps no secret that we no longer log in with.
  void _changeLoginKind({required bool usesToken}) {
    final setting = _of(Setting.usesToken);
    if (setting.value == usesToken) return;
    setting.value = usesToken;
    final unused = _secret(usesToken ? .accountPassword : .oauthToken);
    _changeSecrets(() => _secrets.delete(unused));
  }

  void _onLetIn() {
    final login = _newLogin;
    if (login == null || _isRecovering) return;
    _of(Setting.account).value = login.account;
    _changeLoginKind(usesToken: false);
    _savePassword(login.password);
  }

  /// What sets a password, as the server and as the engine calls it.
  static const _setsPassword = {
    'REGISTER',
    'SETPASS',
    'register',
    'set_password',
  };

  void _onAccount(AccountUpdate update) {
    switch (update) {
      case AccountUpdateRegistered(:final account):
        _onOwnAccount(account, _newPassword);
      case AccountUpdateVerified(:final account):
        _onOwnAccount(account, _unverifiedPassword);
      case AccountUpdateVerificationRequired():
        _unverifiedPassword = _newPassword;
        _newPassword = null;
      case AccountUpdatePasswordChanged():
        // While we recover it belongs to the account that the reader named,
        // which logs in next.
        if (_newPassword case final password?
            when !_isRecovering && account.isNotEmpty) {
          _savePassword(password);
          setUp();
        }
        _newPassword = null;
      case AccountUpdateRecoveryCodeSent() || AccountUpdateRecoveryVerified():
    }
  }

  /// Without the password, as after a restart in between, the reader has to
  /// enter it again.
  void _onOwnAccount(String account, Secret? password) {
    _newPassword = _unverifiedPassword = null;
    _of(Setting.account).value = account;
    _changeLoginKind(usesToken: false);
    if (password != null) _savePassword(password);
    connect();
  }

  void _savePassword(Secret password) {
    _newLogin = (
      account: _of(Setting.account).value,
      password: password,
      takesHistory: false,
    );
    _saveLogin(.accountPassword, password);
  }

  /// Until it is saved, we log in with the one we hold.
  void _saveLogin(SecretKind kind, Secret secret) {
    _isTaken = true;
    _saveSecret(
      _secret(kind),
      secret,
      onEnd: ({required isDone}) {
        final held = _newLogin?.password ?? _newToken?.secret;
        if (_isClosed || !_isTaken || !identical(held, secret)) return;
        if (isDone) _dropNewLogin();
        _isPasswordUnsaved.value = !isDone;
      },
    );
  }

  SecretId _secret(SecretKind kind, {String? chat}) =>
      secretOf(_values, server, kind, chat: chat);

  void _saveSecret(
    SecretId id,
    Secret secret, {
    void Function({required bool isDone})? onEnd,
  }) => _changeSecrets(
    () => _secrets.save(id, secret, replaceLost: true),
    onEnd: onEnd,
  );

  void _changeSecrets(
    Future<void> Function() change, {
    void Function({required bool isDone})? onEnd,
  }) => _savingSecrets = inOrder(_savingSecrets, () async {
    try {
      await change();
      onEnd?.call(isDone: true);
    } on SecretException {
      // The server refuses us without it, and then the reader enters it.
      onEnd?.call(isDone: false);
    }
  });

  void _onJoined(String channel) {
    addChannel(_values, server, channel, fold: fold);
    final key = fold(channel);
    if (_channelKeys.remove(key) case final secret?) {
      _saveSecret(_secret(.channelKey, chat: key), secret);
    }
  }

  /// Takes the new key of a channel, which lets us in again later. An empty one
  /// deletes it.
  void saveChannelKey(String channel, String key) {
    final id = _secret(.channelKey, chat: fold(channel));
    key.isEmpty
        ? _changeSecrets(() => _secrets.delete(id))
        : _saveSecret(id, Secret(key));
  }

  void _moveChannelKey(CaseFolded from, CaseFolded to) {
    if (from == to) return;
    final before = _secret(.channelKey, chat: from);
    final after = _secret(.channelKey, chat: to);
    _changeSecrets(() => _secrets.rename(before, after));
  }

  void _onLeft(String channel) {
    removeChannel(_values, server, channel, fold: fold);
    final key = _secret(.channelKey, chat: fold(channel));
    _changeSecrets(() => _secrets.delete(key));
  }

  Future<T?> _read<T extends Object>(T? Function(ObbyClient) read) =>
      _answerTo((answer) => Read(server, answer, read));

  Future<T?> _answerTo<T extends Object>(
    WorkerCall Function(SendPort answer) call,
  ) async =>
      _isClosed ? null : await _answer((answer) => _post(call(answer))) as T?;

  static Future<Object?> _answer(void Function(SendPort answer) ask) async {
    final answer = ReceivePort();
    ask(answer.sendPort);
    return switch (await answer.first) {
      final RemoteError error => Error.throwWithStackTrace(
        error,
        error.stackTrace,
      ),
      final found => found,
    };
  }

  static bool Function(ObbyClient) _mayKeep(String target) =>
      (client) => client.mayKeep(target);
  static ({String key, String nonce})? Function(ObbyClient) _encrypt(
    String path,
    String into,
  ) => (client) {
    try {
      final (:key, :nonce, :upload) = client.encryptFile(
        File(path).readAsBytesSync(),
      );
      File(into).writeAsBytesSync(upload);
      return (key: key, nonce: nonce);
    } on FileSystemException {
      return null;
    }
  };
  static ClientState _stateOf(ObbyClient client) => client.state();
  static List<TargetSummary> _targetsOf(ObbyClient client) => client.targets();
  static String? _safetyNumberOf(ObbyClient client) => client.safetyNumber;
  static List<Member> Function(ObbyClient) _membersOf(String channel) =>
      (client) => client.members(channel);
  static MemberDetails? Function(ObbyClient) _detailsOf(
    String channel,
    String nick,
  ) =>
      (client) => client.member(channel, nick);
  static Person? Function(ObbyClient) _personOf(String nick) =>
      (client) => client.person(nick);
}
