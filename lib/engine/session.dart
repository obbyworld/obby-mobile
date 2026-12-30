import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:obby_client/obby_client.dart' hide Secret;
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/encryption.dart';
import 'package:obby_mobile/engine/keeping.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/live_value.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/engine/transport/login.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

/// One server, as the screens see it.
final class Session {
  new(
    this.server,
    this._call, {
    required this._values,
    required this._secrets,
    required this._disk,
    required this._memory,
  });

  final String server;
  final void Function(WorkerCall call) _call;
  final ValueStore _values;
  final SecretStore _secrets;
  final HistoryStore _disk;
  final HistoryStore _memory;

  /// How far the connection is, who we are and what the server can do.
  late final ValueListenable<ClientState> state = _state;

  /// Every channel and private chat, with its unread counts.
  late final ValueListenable<List<TargetSummary>> targets = _targets;

  /// Why we are not connected, or null.
  ValueListenable<LinkProblem?> get problem => _problem;

  /// How far each private chat is encrypted. A chat that is not in here is not.
  ValueListenable<Map<CaseFolded, ObbyEventEncryptionChanged>> get encryption =>
      _encryption;

  /// Whether private messages can be sent, and why not.
  ValueListenable<KeysStatus> get keys => _keys;

  /// Everything the engine reports, together for each input. Use it for what
  /// happens once, such as a login step or a refusal.
  Stream<List<ObbyEvent>> get events => _events.stream;

  /// The messages that were added or changed in the saved history. The list is
  /// empty when only a waiting message or a read position changed.
  Stream<List<ChatChanges>> get saved => _saved.stream;

  late final LiveValue<ClientState> _state = LiveValue(
    _notConnected,
    () => _read((answer) => ReadState(server, answer)),
  );
  late final LiveValue<List<TargetSummary>> _targets = LiveValue(
    const [],
    () => _read((answer) => ReadTargets(server, answer)),
  );
  final ValueNotifier<LinkProblem?> _problem = ValueNotifier(null);
  final ValueNotifier<Map<CaseFolded, ObbyEventEncryptionChanged>> _encryption =
      ValueNotifier(const {});
  final ValueNotifier<KeysStatus> _keys = ValueNotifier(.loading);
  EncryptedChats _encrypted = EncryptedChats();
  final Map<CaseFolded, LiveValue<List<Member>>> _members = {};
  final _events = StreamController<List<ObbyEvent>>.broadcast();
  final _saved = StreamController<List<ChatChanges>>.broadcast();

  /// An id for a command that has one. It never comes twice, since a message
  /// that failed keeps its id on the disk.
  static int newId() =>
      _lastId = max(_lastId + 1, DateTime.now().microsecondsSinceEpoch);
  static int _lastId = 0;

  /// Reading the passwords takes a moment, and all calls stay in order.
  Future<void> _calls = Future.value();

  /// The network that the worker has an engine for.
  NetworkKey? _network;

  /// Reports wait here while the encryption keys before them are stored.
  Future<void>? _storing;
  ({SecretId id, Secret keys})? _unsavedKeys;

  /// What we sent and may have to save, once the server took it.
  final Map<CaseFolded, Secret> _channelKeys = {};
  Secret? _newPassword;

  /// What the server asked for with `sts` on this connection.
  int? _stsPort;
  int? _stsDurationS;

  static const _notConnected = ClientState(
    phase: ConnectionPhase.disconnected,
    me: LocalUser(nick: '', modes: '', metadata: {}),
    caps: [],
    isupport: {},
    commands: [],
    bots: [],
    watched: [],
  );

  void send(Command command) {
    if (command case CommandJoin(:final channel, :final key)) {
      _channelKeys.remove(fold(channel));
      if (key != null) _channelKeys[fold(channel)] = Secret(key);
    } else if (command
        case CommandRegister(registration: Registration(:final password)) ||
            CommandSetPassword(:final password)) {
      _newPassword = Secret(password);
    }
    _post(Send(server, command));
  }

  /// Connects now, with the settings as they are now.
  void connect() {
    setUp();
    _calls = _calls.then((_) {
      if (_problem.value is! PasswordMissing) _call(Connect(server));
    });
  }

  /// Trusts this one certificate for this server, and connects.
  void accept(UntrustedCertificate certificate) {
    _of(Setting.acceptedCertificate).value = certificate.id;
    connect();
  }

  /// Everyone in a channel. It stays up to date while somebody listens.
  ValueListenable<List<Member>> membersOf(String channel) {
    final key = fold(channel);
    return _members.putIfAbsent(
      key,
      () => LiveValue(
        const [],
        () => _read((answer) => ReadMembers(server, answer, channel)),
        needsListener: true,
      )..markStale(),
    );
  }

  Future<Person?> person(String nick) =>
      _read((answer) => ReadPerson(server, answer, nick));

  CaseFolded fold(String name) =>
      ObbyClient.fold(name, casemapping: _of(Setting.casemapping).value);

  /// The number others compare to be sure they encrypt with us, or null before
  /// the first encrypted chat.
  Future<String?> safetyNumber() =>
      _read((answer) => ReadSafetyNumber(server, answer));

  Keeping keepingOf(String chat) => keepingFor(
    fold(chat),
    keepsHistory: _values.of(Setting.keepHistory).value,
    encrypted: _encrypted,
    areKeysKnown: _keys.value.areKnown,
    channelPrefixes: _of(Setting.channelPrefixes).value,
    fold: fold,
  );

  ChatKey keyOf(String chat) =>
      (network: networkOf(_values, server), target: fold(chat));

  /// Where the messages of this chat are.
  HistoryStore historyOf(String chat) =>
      keepingOf(chat) == Keeping.saved ? _disk : _memory;

  void handle(WorkerReport report) {
    if (report case Happened(:final account, :final events)) {
      final changed = events.whereType<ObbyEventKeysChanged>().lastOrNull;
      if (changed != null) {
        final id = SecretId(server, .encryptionKeys, account);
        final keys = Secret(jsonEncode(changed.saved.toJson()));
        _afterStoring(() => _saveKeys(id, keys));
      }
    }
    if (_storing == null) {
      _take(report);
    } else {
      _afterStoring(() async => _take(report));
    }
  }

  void _afterStoring(Future<void> Function() act) {
    late final Future<void> done;
    done = _storing = (_storing ?? Future.value())
        .then((_) => act())
        .whenComplete(() {
          if (identical(done, _storing)) _storing = null;
        });
  }

  void _take(WorkerReport report) {
    switch (report) {
      case Happened(:final events):
        events.forEach(_onEvent);
        _events.add(events);
      case KeysLoaded():
        if (_keys.value == .loading) {
          _keys.value = _unsavedOfAccount == null ? .ready : .notSaved;
        }
      case HistorySaved(:final changes):
        _saved.add(changes);
      case LinkChanged(:final problem):
        _problem.value =
            problem ??
            switch (_problem.value) {
              null || Unreachable() || UntrustedCertificate() => null,
              // The end of the link does not solve these.
              final PasswordMissing unsolved => unsolved,
              final LoginFailed unsolved => unsolved,
            };
        _state.markStale();
        _targets.markStale();
        _extendPolicy();
        _stsDurationS = null;
      case SavingFailed():
    }
  }

  /// Leaves the server, and ends once all of it is saved.
  Future<void> close() async {
    final done = ReceivePort();
    _post(Remove(server, done.sendPort));
    await done.first;
    await _storing;
    _state.dispose();
    _targets.dispose();
    _problem.dispose();
    _encryption.dispose();
    _keys.dispose();
    for (final members in _members.values) {
      members.dispose();
    }
    unawaited(_events.close());
    unawaited(_saved.close());
  }

  ValueNotifier<T> _of<T extends Object>(Setting<T> setting) =>
      _values.of(setting, server: server);

  void _post(WorkerCall call) => _calls = _calls.then((_) => _call(call));

  /// Takes the settings as they are now, for the next connection.
  void setUp() => _calls = _calls.then((_) async {
    final (:config, :problem) = await loginOf(server, _values, _secrets);
    await _storing;
    final (:keys, problem: keysProblem) = await encryptionKeysOf(
      server,
      _of(Setting.account).value,
      _secrets,
      unsaved: _unsavedOfAccount,
    );
    final network = networkOf(_values, server);
    if (network != _network) {
      _network = network;
      _encrypted = EncryptedChats();
      _encryption.value = const {};
      _keys.value = .loading;
    }
    if (!_keys.value.areKnown) {
      _keys.value = switch (keysProblem) {
        null => .loading,
        .lost => .lost,
        .unavailable => .unavailable,
      };
    }
    _problem.value = problem == null ? null : PasswordMissing(problem);
    _call(
      SetUp(
        server: server,
        network: network,
        endpoint: Endpoint.of(_values, server, now: DateTime.now()),
        config: config,
        channels: await channelsOf(server, _values, _secrets),
        casemapping: _of(Setting.casemapping).value,
        channelPrefixes: _of(Setting.channelPrefixes).value,
        encryptionKeys: keys,
      ),
    );
    _state.markStale();
    _targets.markStale();
  });

  /// Tries again what the key store refused.
  void retryKeys() {
    if (_keys.value == .unavailable) setUp();
    if (_unsavedKeys case (:final id, :final keys)) {
      _afterStoring(() => _saveKeys(id, keys));
    }
  }

  Secret? get _unsavedOfAccount => switch (_unsavedKeys) {
    (:final id, :final keys) when id.owner == _of(Setting.account).value =>
      keys,
    _ => null,
  };

  Future<void> _saveKeys(SecretId id, Secret keys) async {
    final isSaved = await _saveSecret(id, keys);
    if (id.owner != _of(Setting.account).value) return;
    _unsavedKeys = isSaved ? null : (id: id, keys: keys);
    _keys.value = isSaved ? .ready : .notSaved;
  }

  /// The same person goes on with the account, so who may not get plain text
  /// has to stay known, or known to be unknown.
  Future<bool> _takeKeysTo(String account) async {
    final before = _of(Setting.account).value;
    if (account == before) return true;
    Secret? keys;
    try {
      keys = await _secrets.read(SecretId(server, .encryptionKeys, before));
    } on SecretException {
      keys = const Secret('');
    }
    return keys == null ||
        await _saveSecret(SecretId(server, .encryptionKeys, account), keys);
  }

  void _onEvent(ObbyEvent event) {
    _encrypted.follow(event);
    switch (event) {
      case ObbyEventEncryptionChanged(:final nick):
        _encryption.value = {..._encryption.value, fold(nick): event};
      case ObbyEventKeysRejected(:final reason):
        if (_keys.value == .loading) {
          _keys.value = reason == .unsupportedVersion ? .tooNew : .damaged;
        }
      case ObbyEventLoggedIn():
        _problem.value = null;
        _state.markStale();
      case ObbyEventSaslFailed(:final reason):
        _problem.value = LoginFailed(reason);
      case ObbyEventStsPolicy(:final port, :final durationS):
        _stsPort = port ?? _stsPort;
        _stsDurationS = durationS ?? _stsDurationS;
        _extendPolicy();
      case ObbyEventIsupportToken(:final token, :final value):
        _keepNameRule(token, value ?? '');
        _state.markStale();
      case ObbyEventAccount(:final update):
        _onAccount(update);
      case ObbyEventModelChanged(:final change):
        _onChange(change);
      case ObbyEventTypingChanged() || ObbyEventHistoryPage():
        _targets.markStale();
      case ObbyEventCapabilitiesAcknowledged() ||
          ObbyEventRegistered() ||
          ObbyEventLoggedOut() ||
          ObbyEventAllowedCommandsChanged() ||
          ObbyEventBotsChanged() ||
          ObbyEventVoice() ||
          ObbyEventCallEnded() ||
          ObbyEventPresenceChanged() ||
          ObbyEventServerReply():
        _state.markStale();
      case ObbyEventLoginStep() ||
          ObbyEventTwoFactor() ||
          ObbyEventPersistenceChanged() ||
          ObbyEventBouncerNetworkChanged() ||
          ObbyEventBouncerNetworkRemoved() ||
          ObbyEventNickInUse() ||
          ObbyEventLinkDead() ||
          ObbyEventReconnectAfter() ||
          ObbyEventCommandTimedOut() ||
          ObbyEventAuthToken() ||
          ObbyEventServicesChanged() ||
          ObbyEventPushRegistered() ||
          ObbyEventPushUnregistered() ||
          ObbyEventCallOfferNeeded() ||
          ObbyEventSendConfirmed() ||
          ObbyEventSendFailed() ||
          ObbyEventHistoryFailed() ||
          ObbyEventHistoryGap() ||
          ObbyEventMaskListed() ||
          ObbyEventChannelListed() ||
          ObbyEventInviteLinks() ||
          ObbyEventNamedModesOffered() ||
          ObbyEventInvited() ||
          ObbyEventCommandRefused() ||
          ObbyEventLineRefused() ||
          ObbyEventKeysChanged() ||
          ObbyEventMessageWithheld() ||
          ObbyEventRawLine() ||
          ObbyEventTagMessage():
    }
  }

  void _onChange(ModelChange change) {
    switch (change) {
      case ModelChangeMessageAdded() ||
          ModelChangeChannelTopicChanged() ||
          ModelChangeChannelModesChanged() ||
          ModelChangeReadMarkerMoved():
        _targets.markStale();
      case ModelChangeChannelJoined(:final channel):
        _onJoined(channel);
        _targets.markStale();
      case ModelChangeChannelParted(:final channel, :final why):
        // A refused channel may let us in again, so it stays on the list.
        if (why is! PartedRefused) _onLeft(channel);
        _targets.markStale();
      case ModelChangeMemberChanged(:final channel) ||
          ModelChangeMemberLeft(:final channel) ||
          ModelChangeMembersReset(:final channel):
        if (_members.isNotEmpty) _members[fold(channel)]?.markStale();
        _targets.markStale();
      case ModelChangePersonChanged() || ModelChangeMetadataChanged():
        _markPeopleStale();
      case ModelChangeNickChanged(:final from, :final to):
        _onRenamed(from, to);
        _markPeopleStale();
      case ModelChangeChannelRenamed(:final from, :final to):
        _onRenamed(from, to);
        _targets.markStale();
      case ModelChangeMessageEdited() || ModelChangeWhoisReceived():
    }
  }

  void _markPeopleStale() {
    for (final members in _members.values) {
      members.markStale();
    }
    _state.markStale();
    _targets.markStale();
  }

  void _keepNameRule(String token, String value) {
    final setting = switch (token) {
      'CASEMAPPING' => Setting.casemapping,
      'CHANTYPES' => Setting.channelPrefixes,
      _ => null,
    };
    if (setting != null) _change(setting, (_) => value);
  }

  /// A policy counts from the last moment we were connected.
  void _extendPolicy() {
    final durationS = _stsDurationS;
    if (durationS == null || _of(Setting.isSecure).value) return;
    final until = DateTime.now().add(Duration(seconds: durationS));
    if (_stsPort case final port?) _of(Setting.stsPort).value = port;
    _of(Setting.stsUntilMs).value = until.millisecondsSinceEpoch;
  }

  void _onAccount(AccountUpdate update) {
    switch (update) {
      case AccountUpdateRegistered(:final account) ||
          AccountUpdateVerified(:final account):
        unawaited(
          _savePassword().then((isSaved) async {
            if (!isSaved || !await _takeKeysTo(account)) return;
            _of(Setting.account).value = account;
            connect();
          }),
        );
      case AccountUpdatePasswordChanged():
        unawaited(
          _savePassword().then((isSaved) {
            if (isSaved) setUp();
          }),
        );
      case AccountUpdateVerificationRequired() ||
          AccountUpdateRecoveryCodeSent() ||
          AccountUpdateRecoveryVerified():
    }
  }

  Future<bool> _savePassword() async {
    final password = _newPassword;
    if (password == null) return false;
    _newPassword = null;
    return await _saveSecret(SecretId(server, .accountPassword), password);
  }

  Future<bool> _saveSecret(SecretId id, Secret secret) async {
    try {
      await _secrets.save(id, secret, replaceLost: true);
      return true;
    } on SecretException catch (error) {
      // A lost channel key only has to be entered again.
      if (id.kind == .accountPassword) {
        _problem.value = PasswordMissing(error.problem);
      }
      return false;
    }
  }

  void _onJoined(String channel) {
    final key = fold(channel);
    _change(
      Setting.joinedChannels,
      (names) =>
          names.any((name) => fold(name) == key) ? names : [...names, channel],
    );
    if (_channelKeys.remove(key) case final secret?) {
      unawaited(_saveSecret(SecretId(server, .channelKey, key), secret));
    }
  }

  void _onLeft(String channel) {
    final key = fold(channel);
    _change(
      Setting.joinedChannels,
      (names) => [
        for (final name in names)
          if (fold(name) != key) name,
      ],
    );
    _secrets.delete(SecretId(server, .channelKey, key)).ignore();
  }

  void _onRenamed(String from, String to) {
    final (before, after) = (fold(from), fold(to));
    _values.renameChat(server, before, after);
    _change(
      Setting.joinedChannels,
      (names) => [
        for (final name in names)
          if (fold(name) == before) to else name,
      ],
    );
    _change(Setting.pinnedChats, (chats) => _replaced(chats, before, after));
    _change(
      Setting.channelTree,
      (tree) => [
        for (final node in tree)
          switch (node) {
            {'items': final List<Object?> items} &&
                final Map<Object?, Object?> folder =>
              {...folder, 'items': _replaced(items, before, after)},
            _ when node == before => after,
            _ => node,
          },
      ],
    );
  }

  static List<T> _replaced<T>(List<T> items, T before, T after) => [
    for (final item in items)
      if (item == before) after else item,
  ];

  /// Leaves the file and the listeners alone when nothing changes.
  void _change<T extends Object>(Setting<T> setting, T Function(T) change) {
    final value = _of(setting);
    final changed = change(value.value);
    if (jsonEncode(changed) != jsonEncode(value.value)) value.value = changed;
  }

  Future<T?> _read<T extends Object>(
    Read<T> Function(SendPort answer) of,
  ) async {
    final answer = ReceivePort();
    _post(of(answer.sendPort));
    return await answer.first as T?;
  }
}
