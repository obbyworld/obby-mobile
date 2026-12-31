import 'dart:async';
import 'dart:io';

import 'package:drift/isolate.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_mobile/app/bouncer_networks.dart';
import 'package:obby_mobile/app/chat_notifier.dart';
import 'package:obby_mobile/app/server_news.dart';
import 'package:obby_mobile/data/db/history_database.dart'
    show HistoryTooNewException;
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/pushes.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/servers/public_servers.dart';
import 'package:path/path.dart' as p;

enum StartProblem { failed, settingsDamaged, historyDamaged, historyTooNew }

/// Opens what the app runs on. The settings are there at once, so the first
/// frame has the saved servers, and the rest follows with [run].
final class Startup extends ChangeNotifier {
  /// Throws a [FileSystemException] when the system refuses to read the
  /// settings.
  new(
    this._folders, {
    required this._notified,
    this._networkChanges = const Stream.empty(),
    this._gateNetwork = const GateNetwork(),
    this._isLookingAt = _never,
  }) : _isFreshInstall = _folders.isFreshInstall,
       values = ValueStore.open(_folders.values);

  final AppFolders _folders;
  final Stream<void> _networkChanges;
  final GateNetwork _gateNetwork;
  final IsLookingAt _isLookingAt;
  static bool _never(Session session, String chat) => false;
  final bool _isFreshInstall;

  final ValueStore values;
  late final Drafts drafts = Drafts.open(values, _folders.attachments);

  /// The one way to the network for all that is not IRC.
  late final Gate gate = Gate(
    cacheDirectory: Directory(p.join(_folders.noBackup.path, 'media')),
    network: _gateNetwork,
  );

  /// Plays on whichever server and chat are open.
  final MediaPlayer player = MediaPlayer();

  late final PublicServers publicServers = PublicServers(gate);

  late final Calls calls = Calls(values)..current.addListener(_onCall);

  void _onCall() {
    calls.current.value?.phase.addListener(_quietPlayer);
    _quietPlayer();
  }

  /// The people in a call would hear what plays.
  void _quietPlayer() =>
      player.isBlocked = switch (calls.current.value?.phase.value) {
        CallJoining() ||
        CallNeedsConsent() ||
        CallRunning() ||
        CallReturning() => true,
        CallOver() || null => false,
      };

  /// Null until the key store has opened.
  SecretStore? get secrets => _secrets;
  SecretStore? _secrets;

  /// Null until the first [run] has worked.
  Connections? get connections => _connections;
  Connections? _connections;

  /// What waits on each server, by its session.
  Map<Session, ServerNews> get news => _news;
  final Map<Session, ServerNews> _news = {};
  final Map<Session, ChatNotifier> _notifiers = {};
  final ShownNotifications _notified;

  ChatNotifier? notifierOf(String server) => _notifiers[connections?[server]];

  StartProblem? get problem => _problem;
  late StartProblem? _problem = values.file.damaged == null
      ? null
      : StartProblem.settingsDamaged;

  /// What is saved on the disk. Null until it has opened.
  HistoryReader? get history => _disk?.read;

  HistoryStore? _memory;
  HistoryStore? _disk;

  Future<void>? _running;

  /// Connects to every server. Can be repeated after it failed.
  Future<void> run() async {
    await _run(connects: true);
    connections?.connect();
    await connections?.push.start();
  }

  Future<void> _run({required bool connects}) =>
      _running ??= _open(connects: connects)
          .whenComplete(() => _running = null);

  Future<void> _open({required bool connects}) async {
    if (connections != null) return;
    if (_problem == StartProblem.failed) dismissProblem();
    // The chat that opened a picker still asks for what it gave.
    if (!_isPicking) unawaited(deletePickerCopies());
    unawaited(gate.deleteLeftovers());
    try {
      final secrets = _secrets ??= await SecretStore.open(
        _folders.secretNames,
        isFreshInstall: _isFreshInstall,
      );
      final memory = _memory ??= await HistoryStore.openInMemory();
      final disk = _disk ??= await _openHistory();
      final connections = await Connections.start(
        values: values,
        secrets: secrets,
        drafts: drafts,
        disk: disk,
        memory: memory,
        gate: gate,
        networkChanges: _networkChanges,
        connects: connects,
      );
      _connections = connections..sessions.addListener(_followSessions);
      _followSessions();
    } on FileSystemException {
      _problem = StartProblem.failed;
    } on SecretException {
      _problem = StartProblem.failed;
    } on DriftRemoteException {
      _problem = StartProblem.failed;
    } on ConnectionsError {
      _problem = StartProblem.failed;
    }
    notifyListeners();
  }

  /// Does what the reader pressed in a notification, and connects to no other
  /// server for it. Returns false when it has to wait.
  Future<bool> press(Press press) async {
    final server = press.about.server;
    await _run(connects: false);
    final notifier = notifierOf(server);
    if (notifier == null) return connections != null;
    connections!
      ..connect(server)
      ..wake(server);
    return await notifier.press(press);
  }

  final List<Pushed> _pushed = [];

  /// Shows what a push brought, without the network. What we cannot save now
  /// comes with the history later.
  Future<void> readPushed(Pushed pushed) async {
    _pushed.add(pushed);
    await _run(connects: false);
    final all = [..._pushed];
    _pushed.clear();
    await connections?.push.read(all);
    await _notifiers.values.map((notifier) => notifier.isUpToDate).wait;
  }

  bool get _isPicking => values.servers.any(
    (server) => values
        .chatsOf(server)
        .any(
          (chat) =>
              values.of(Setting.picking, server: server, chat: chat).value,
        ),
  );

  void _followSessions() {
    final connections = _connections!;
    final histories = [_disk!.read, _memory!.read];
    final sessions = connections.sessions.value;
    _news.removeWhere((session, news) {
      final isGone = !sessions.contains(session);
      if (isGone) {
        news.dispose();
      }
      return isGone;
    });
    _notifiers.removeWhere((session, notifier) {
      final isGone = !sessions.contains(session);
      if (isGone) notifier.dispose(isGone: true);
      return isGone;
    });
    for (final session in sessions) {
      _notifiers[session] ??= ChatNotifier(
        session,
        values,
        drafts,
        histories,
        _notified,
        isLookingAt: _isLookingAt,
      );
      _news[session] ??= ServerNews(
        session,
        values,
        histories,
        gate,
        player: player,
        networks: BouncerNetworks(session, values, connections),
      );
    }
  }

  /// Leaves every server and closes the files.
  Future<void> close() => _closing ??= _close();
  Future<void>? _closing;

  Future<void> _close() async {
    _connections?.sessions.removeListener(_followSessions);
    player.stop();
    calls.leave();
    gate.close();
    for (final news in _news.values) {
      news.dispose();
    }
    _news.clear();
    for (final notifier in _notifiers.values) {
      notifier.dispose(isGone: false);
    }
    _notifiers.clear();
    // The next run has no more of what was only in the memory.
    _notified.shown.clear();
    await _connections?.close();
    await _disk?.closeForAll();
    await _memory?.closeForAll();
    _connections = null;
    _disk = _memory = null;
  }

  void dismissProblem() {
    _problem = null;
    notifyListeners();
  }

  /// The messages of this run stay in the memory while a newer app owns the
  /// file.
  Future<HistoryStore> _openHistory() async {
    try {
      final disk = await HistoryStore.open(_folders.history);
      if (disk.damaged != null) _problem ??= StartProblem.historyDamaged;
      return disk;
    } on HistoryTooNewException {
      _problem = StartProblem.historyTooNew;
      return await HistoryStore.openInMemory();
    }
  }
}
