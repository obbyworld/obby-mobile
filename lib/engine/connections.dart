import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:drift/isolate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

/// Every server of the reader, each with its [Session].
final class Connections {
  new _(this._values, this._secrets, this._disk, this._memory);

  /// Starts the worker and connects to every saved server that is on.
  ///
  /// [networkChanges] only makes us check the links earlier.
  static Future<Connections> start({
    required ValueStore values,
    required SecretStore secrets,
    required HistoryStore disk,
    required HistoryStore memory,
    Stream<void> networkChanges = const Stream.empty(),
  }) async {
    final connections = Connections._(values, secrets, disk, memory);
    await connections._start(networkChanges);
    values.of(Setting.servers).value.forEach(connections.add);
    return connections;
  }

  final ValueStore _values;
  final SecretStore _secrets;
  final HistoryStore _disk;
  final HistoryStore _memory;
  final Map<String, Session> _sessions = {};
  final ReceivePort _reports = ReceivePort();
  final ReceivePort _errors = ReceivePort();
  late final Isolate _isolate;
  late final SendPort _worker;
  late final StreamSubscription<void> _networkChanges;
  late final AppLifecycleListener _lifecycle;
  final ValueNotifier<int?> _savingFailure = ValueNotifier(null);

  /// SQLite's result code while it refuses to save, such as 13 for a full disk.
  ValueListenable<int?> get savingFailure => _savingFailure;

  Session? operator [](String server) => _sessions[server];

  /// Makes a saved server known, and connects to it when it is on.
  Session add(String server) => _sessions.putIfAbsent(server, () {
    final session = Session(
      server,
      _worker.send,
      values: _values,
      secrets: _secrets,
      disk: _disk,
      memory: _memory,
    );
    _connectIfOn(session);
    return session;
  });

  /// Leaves a server. What we keep for it can be deleted after this.
  Future<void> remove(String server) async {
    await _sessions[server]?.close();
    _sessions.remove(server);
  }

  /// Leaves every server and stops the worker. The history stays open.
  Future<void> close() async {
    _values.of(Setting.keepHistory).removeListener(_sendKeepHistory);
    _values.of(Setting.historyLimitMb).removeListener(_trim);
    _lifecycle.dispose();
    await _networkChanges.cancel();
    await _sessions.keys.toList().map(remove).wait;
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
    _errors.listen(_onError);
    _isolate = await startWorker((
      reports: _reports.sendPort,
      disk: _disk.ports,
      memory: _memory.ports,
      keepsHistory: _values.of(Setting.keepHistory).value,
    ), errors: _errors.sendPort);
    _worker = await started.future;

    _values.of(Setting.keepHistory).addListener(_sendKeepHistory);
    _values.of(Setting.historyLimitMb).addListener(_trim);
    _lifecycle = AppLifecycleListener(onResume: _checkLinks);
    _networkChanges = networkChanges.listen((_) => _checkLinks());
  }

  void _checkLinks() {
    _worker.send(const CheckLinks());
    for (final session in _sessions.values) {
      // The key store answers after the first unlock of the phone.
      if (session.problem.value case PasswordMissing(reason: .unavailable)) {
        _connectIfOn(session);
      } else {
        session.retryKeys();
      }
    }
  }

  void _connectIfOn(Session session) =>
      _values.of(Setting.isEnabled, server: session.server).value
      ? session.connect()
      : session.setUp();

  void _sendKeepHistory() =>
      _worker.send(KeepHistory(isOn: _values.of(Setting.keepHistory).value));

  void _trim() => unawaited(
    _tidy(
      () => _disk.write.trim(
        _values.of(Setting.historyLimitMb).value * 1024 * 1024,
      ),
    ),
  );

  /// A full disk must not keep us offline.
  Future<void> _tidy(Future<void> Function() write) async {
    try {
      await write();
    } on DriftRemoteException catch (error) {
      _savingFailure.value = sqliteCodeOf(error);
    }
  }

  void _onReport(WorkerReport report) {
    if (report case SavingFailed(:final code)) _savingFailure.value = code;
    _sessions[report.server]?.handle(report);
  }

  /// The text of an error may quote a message, so only its trace leaves.
  void _onError(Object? error) {
    final [_, trace as String?] = error! as List<Object?>;
    Zone.current.handleUncaughtError(
      ConnectionsError(),
      StackTrace.fromString(trace ?? ''),
    );
  }
}

/// Something in the worker failed that should never fail. The stack trace says
/// where.
final class ConnectionsError extends Error;
