import 'dart:async';
import 'dart:isolate';

import 'package:drift/isolate.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/engine/connection.dart';
import 'package:obby_mobile/engine/saved_chats.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

typedef WorkerStart = ({
  SendPort reports,
  HistoryPorts disk,
  HistoryPorts memory,
  bool keepsHistory,
});

/// Starts the isolate that owns every engine, socket and timer. Its first
/// report is the port that takes a [WorkerCall].
Future<Isolate> startWorker(WorkerStart start, {required SendPort errors}) =>
    Isolate.spawn(
      _run,
      start,
      debugName: 'connections',
      errorsAreFatal: false,
      onError: errors,
    );

Future<void> _run(WorkerStart start) async {
  installNetworkGuard();
  final calls = ReceivePort();
  final worker = _Worker(
    start.reports.send,
    disk: await HistoryStore.connect(start.disk),
    memory: await HistoryStore.connect(start.memory),
    keepsHistory: start.keepsHistory,
  );
  calls.listen((call) => worker.handle(call as WorkerCall));
  start.reports.send(calls.sendPort);
}

final class _Worker {
  new(
    this._report, {
    required this._disk,
    required this._memory,
    required this._keepsHistory,
  });

  final void Function(WorkerReport report) _report;
  final HistoryStore _disk;
  final HistoryStore _memory;
  bool _keepsHistory;

  /// Each one waits for its saved chats, and its calls wait for it. It is null
  /// after something failed that never should.
  final Map<String, Future<Connection?>> _connections = {};

  void handle(WorkerCall call) {
    switch (call) {
      case SetUp(:final server):
        _connections[server] = _setUp(call, _connections[server])
            .then<Connection?>((connection) => connection)
            .onError<Object>((error, trace) {
              Zone.current.handleUncaughtError(error, trace);
              return null;
            });
      case Connect(:final server):
        _with(server, (connection) => connection?.connect());
      case Send(:final server, :final command):
        _with(server, (connection) => connection?.send(command));
      case Read(:final server, :final answer):
        _with(
          server,
          (connection) => call.answerFrom(connection?.client),
          answer: answer,
        );
      case Ask(:final server, :final answer, :final command):
        _with(server, (connection) {
          if (connection == null) return answer.send(null);
          connection.ask(command, answer);
        }, answer: answer);
      case Remove(:final server, :final done):
        _with(server, (connection) async {
          await connection?.close();
          done.send(null);
        }, answer: done);
        unawaited(_connections.remove(server));
      case CheckLinks():
        for (final server in _connections.keys) {
          _with(server, (connection) => connection?.checkLink());
        }
      case KeepHistory(:final isOn):
        _keepsHistory = isOn;
        for (final server in _connections.keys) {
          _with(server, (connection) => connection?.saver.keepsHistory = isOn);
        }
    }
  }

  /// Whoever waits for the [answer] also gets the error, but only its trace,
  /// since the text may quote a message.
  void _with(
    String server,
    FutureOr<void> Function(Connection? connection) act, {
    SendPort? answer,
  }) {
    final done = (_connections[server] ?? Future.value()).then(act);
    if (answer == null) return;
    unawaited(
      done.onError<Object>(
        (_, trace) => answer.send(RemoteError('the engine failed', '$trace')),
      ),
    );
  }

  Future<Connection> _setUp(SetUp setUp, Future<Connection?>? before) async {
    final known = await before;
    if (known != null) {
      if (known.engine == setUp.engine) return known..update(setUp);
      await known.close();
      await _takeHistoryAlong(known.network, setUp);
    }
    return Connection(
      setUp,
      _report,
      chats: await savedChatsOf(setUp, disk: _disk, memory: _memory),
      disk: _disk,
      memory: _memory,
      inMemory: {
        for (final chat in await _memory.read.summaries(setUp.network))
          chat.target,
      },
      keepsHistory: _keepsHistory,
      // It may have changed them after we were asked for the new one.
      keys: known?.newestKeys ?? setUp.encryptionKeys,
    );
  }

  /// A guest who gets an account goes on with the same chats.
  Future<void> _takeHistoryAlong(NetworkKey before, SetUp setUp) async {
    final SetUp(network: account, :engine) = setUp;
    final (:address, login: _, :bouncerNetwork) = account;
    final guest = (address: address, login: '', bouncerNetwork: bouncerNetwork);
    if (before != guest) return;
    try {
      for (final history in [_disk, _memory]) {
        await history.write.moveHistory(guest, account);
        final chats = await history.read.summaries(account);
        _report(
          HistorySaved(engine, [
            for (final ChatSummary(:target) in chats)
              (
                chat: (network: account, target: target),
                added: const [],
                edited: const [],
              ),
          ], null),
        );
      }
    } on DriftRemoteException {
      // The chats start anew, and the old ones stay with the guest.
    }
  }
}
