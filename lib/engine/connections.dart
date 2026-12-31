import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:collection/collection.dart';
import 'package:drift/isolate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/chat_timeline.dart' show ifOpen, ifReadable;
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/push_registrations.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker.dart';
import 'package:obby_mobile/engine/worker_calls.dart';
import 'package:sqlite3/common.dart' show SqlError;

/// Every server of the reader, each with its [Session].
final class Connections {
  new _(
    this._values,
    this._secrets,
    this._drafts,
    this._disk,
    this._memory,
    this._gate,
    this._only,
  );

  /// Starts the worker and connects to every saved server that is on, or to
  /// none before [connect] without [connects].
  ///
  /// [networkChanges] only makes us check the links earlier. Throws a
  /// [ConnectionsError] when the worker cannot start.
  static Future<Connections> start({
    required ValueStore values,
    required SecretStore secrets,
    required Drafts drafts,
    required HistoryStore disk,
    required HistoryStore memory,
    required Gate gate,
    Stream<void> networkChanges = const Stream.empty(),
    bool connects = true,
  }) async {
    final connections = Connections._(
      values,
      secrets,
      drafts,
      disk,
      memory,
      gate,
      connects ? null : const {},
    );
    await connections._start(networkChanges);
    values.of(Setting.servers).value.forEach(connections.add);
    return connections;
  }

  final ValueStore _values;
  final SecretStore _secrets;
  final Drafts _drafts;
  final HistoryStore _disk;
  final HistoryStore _memory;
  final Gate _gate;

  /// Those we connect to in a run without a window, or null for all.
  Set<String>? _only;
  final ValueNotifier<List<Session>> _sessions = ValueNotifier(const []);

  /// Those we are leaving, which can still report something to store.
  final Set<Session> _leaving = {};
  final ReceivePort _reports = ReceivePort();
  final ReceivePort _errors = ReceivePort();
  late final Isolate _isolate;
  late final SendPort _worker;
  late final StreamSubscription<void> _networkChanges;
  late final AppLifecycleListener _lifecycle;
  final ValueNotifier<int?> _savingFailure = ValueNotifier(null);

  /// SQLite's result code while it refuses to save, such as 13 for a full disk.
  ValueListenable<int?> get savingFailure => _savingFailure;

  ValueListenable<List<Session>> get sessions => _sessions;

  late final PushRegistrations push = PushRegistrations(
    _sessions,
    _values,
    _secrets,
  );

  Session? operator [](String server) =>
      _sessions.value.firstWhereOrNull((session) => session.server == server);

  /// Makes a saved server known, and connects to it when it is on.
  Session add(String server) {
    if (this[server] case final known?) return known;
    final session = Session(
      server,
      _worker.send,
      values: _values,
      secrets: _secrets,
      drafts: _drafts,
      disk: _disk,
      memory: _memory,
      gate: _gate,
    );
    _sessions.value = [..._sessions.value, session];
    _connectIfOn(session);
    return session;
  }

  /// Leaves a server and deletes all we keep for it. Its saved chats stay with
  /// [keepsHistory], for when it is added again. After an error this can be
  /// repeated. Give a new server an id of its own, or its settings may go too.
  Future<void> forget(String server, {bool keepsHistory = false}) async {
    if (this[server] case final session?) await _leave(session);
    await forgetServer(
      server,
      histories: [if (!keepsHistory) _disk, _memory],
      drafts: _drafts,
      secrets: _secrets,
      values: _values,
      gate: _gate,
    );
    PaintingBinding.instance.imageCache.clear();
  }

  /// Deletes what was said in every chat, and all pictures. Returns whether
  /// that worked.
  Future<bool> clearHistory() async {
    // What still waits to be saved would come back after this.
    await _sessions.value.map((session) => session.finishSaving()).wait;
    var isDone = true;
    try {
      for (final session in _sessions.value) {
        await session.outbox.deleteFiles();
      }
    } on FileSystemException {
      isDone = false;
    }
    try {
      await _disk.write.clearEverything();
    } on DriftRemoteException {
      isDone = false;
    }
    await _memory.write.clearEverything();
    await _sessions.value.map((session) => session.forgetClosedChats()).wait;
    try {
      for (final server in _values.of(Setting.servers).value) {
        await _gate.forgetServer(server);
      }
    } on FileSystemException {
      isDone = false;
    }
    PaintingBinding.instance.imageCache.clear();
    for (final session in _sessions.value) {
      session.onHistoryCleared();
    }
    await measureHistory();
    return isDone;
  }

  /// Leaves every server and stops the worker. The history stays open.
  Future<void> close() async {
    push.dispose();
    _ruleSettings.removeListener(_sendRules);
    _values.of(Setting.historyLimitMb).removeListener(_trim);
    _lifecycle.dispose();
    await _networkChanges.cancel();
    await _sessions.value.map(_leave).wait.whenComplete(_stopWorker);
  }

  Future<void> _leave(Session session) async {
    _sessions.value = [
      for (final other in _sessions.value)
        if (other != session) other,
    ];
    _leaving.add(session);
    await session.close().whenComplete(() => _leaving.remove(session));
  }

  void _stopWorker() {
    _isolate.kill();
    _reports.close();
    _errors.close();
  }

  Future<void> _start(Stream<void> networkChanges) async {
    final stopped = jsonEncode(const SendFailureUnanswered().toJson());
    await _tidy(() => _disk.write.failUnfinishedSends(stopped));
    _trim();

    final started = Completer<SendPort>();
    _reports.listen(
      (report) => switch (report) {
        final SendPort worker => started.complete(worker),
        _ => _onReport(report as WorkerReport),
      },
    );
    _errors.listen((error) {
      if (started.isCompleted) return _onError(error);
      started.completeError(ConnectionsError(), _traceOf(error));
    });
    _isolate = await startWorker((
      reports: _reports.sendPort,
      disk: _disk.ports,
      memory: _memory.ports,
      rules: _rules,
    ), errors: _errors.sendPort);
    try {
      _worker = await started.future;
    } on ConnectionsError {
      _stopWorker();
      rethrow;
    }

    _ruleSettings.addListener(_sendRules);
    _values.of(Setting.historyLimitMb).addListener(_trim);
    _lifecycle = AppLifecycleListener(onResume: wake);
    _networkChanges = networkChanges.listen((_) => wake());
  }

  /// Connects at once where the link is gone, after we slept or moved to
  /// another network.
  void wake([String? only]) {
    _worker.send(CheckLinks(only));
    for (final session in _sessions.value) {
      // The key store answers after the first unlock of the phone.
      if (session.problem.value case PasswordMissing(reason: .unavailable)) {
        _connectIfOn(session);
      } else {
        session.retryKeys();
      }
    }
  }

  /// Connects to [server] as well, or to every one.
  void connect([String? server]) {
    final only = _only;
    if (only == null || only.contains(server)) return;
    _only = server == null ? null : {...only, server};
    for (final session in _sessions.value) {
      if (!only.contains(session.server) && _isWanted(session)) {
        session.connect();
      }
    }
  }

  bool _isWanted(Session session) =>
      (_only?.contains(session.server) ?? true) &&
      _values.of(Setting.isEnabled, server: session.server).value;

  void _connectIfOn(Session session) =>
      _isWanted(session) ? session.connect() : session.setUp();

  late final Listenable _ruleSettings = Listenable.merge([
    _values.of(Setting.keepHistory),
    _values.of(Setting.ignoreList),
    _values.of(Setting.mentionWords),
  ]);

  SavingRules get _rules => (
    keepsHistory: _values.of(Setting.keepHistory).value,
    ignored: _values.of(Setting.ignoreList).value,
    mentionWords: _values.of(Setting.mentionWords).value,
  );

  void _sendRules() => _worker.send(ChangeRules(_rules));

  /// What the saved messages take up on the disk, once we know it.
  ValueListenable<int?> get historyBytes => _historyBytes;
  final ValueNotifier<int?> _historyBytes = ValueNotifier(null);

  Future<void> measureHistory() async =>
      _historyBytes.value = await ifReadable(_disk.read.usedBytes());

  static const int _bytesPerMb = 1024 * 1024;
  static const int _mostInMemory = 50 * _bytesPerMb;

  void _trim() {
    final onDisk = _values.of(Setting.historyLimitMb).value * _bytesPerMb;
    unawaited(
      _tidy(() => _disk.write.trim(onDisk)).then((_) => measureHistory()),
    );
    unawaited(_tidy(() => _memory.write.trim(_mostInMemory)));
  }

  int _untrimmed = 0;

  void _trimSometimes(List<ChatChanges> changes) {
    _untrimmed += changes.map((change) => change.added.length).sum;
    if (_untrimmed < 5000) return;
    _untrimmed = 0;
    _trim();
  }

  /// A full disk must not keep us offline.
  Future<void> _tidy(Future<void> Function() write) async {
    try {
      await ifOpen(write());
    } on DriftRemoteException catch (error) {
      _savingFailure.value = sqliteCodeOf(error);
    }
  }

  void _onReport(WorkerReport report) {
    if (report case HistorySaved(:final changes, :final diskResult)) {
      if (diskResult != null) {
        _savingFailure.value = diskResult == SqlError.SQLITE_OK
            ? null
            : diskResult;
      }
      _trimSometimes(changes);
    }
    for (final session in {..._sessions.value, ..._leaving}) {
      session.handle(report);
    }
  }

  void _onError(Object? error) =>
      Zone.current.handleUncaughtError(ConnectionsError(), _traceOf(error));

  /// The text of an error may quote a message, so only its trace leaves.
  static StackTrace _traceOf(Object? error) {
    final [_, trace as String?] = error! as List<Object?>;
    return StackTrace.fromString(trace ?? '');
  }
}

/// Something in the worker failed that should never fail. The stack trace says
/// where.
final class ConnectionsError implements Exception;
