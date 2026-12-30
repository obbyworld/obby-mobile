import 'dart:async';
import 'dart:isolate';

import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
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

  /// Each one waits for its saved chats, and its calls wait for it.
  final Map<String, Future<Connection>> _connections = {};

  void handle(WorkerCall call) {
    switch (call) {
      case SetUp(:final server):
        _connections[server] = _setUp(call, _connections[server]);
      case Connect(:final server):
        _with(server, (connection) => connection.connect());
      case Send(:final server, :final command):
        _with(server, (connection) => connection.send(command));
      case Read(:final server, :final answer):
        _with(server, (connection) => answer.send(connection.read(call)));
        if (!_connections.containsKey(server)) answer.send(null);
      case Remove(:final server, :final done):
        unawaited(_remove(server).whenComplete(() => done.send(null)));
      case CheckLinks():
        for (final server in _connections.keys) {
          _with(server, (connection) => connection.checkLink());
        }
      case KeepHistory(:final isOn):
        _keepsHistory = isOn;
        for (final server in _connections.keys) {
          _with(server, (connection) => connection.saver.keepsHistory = isOn);
        }
    }
  }

  Future<void> _remove(String server) async =>
      await (await _connections.remove(server))?.close();

  void _with(String server, void Function(Connection connection) act) =>
      _connections[server]?.then(act);

  /// Another address or account is another network with chats of its own, so it
  /// gets an engine of its own.
  Future<Connection> _setUp(SetUp setUp, Future<Connection>? before) async {
    if (await before case final known?) {
      if (known.network == setUp.network) return known..update(setUp);
      await known.close();
    }
    final SetUp(:server, :network, :casemapping, :channelPrefixes) = setUp;
    return Connection(
      setUp,
      await savedChatsOf(setUp, _disk.read),
      ChatSaver(
        disk: _disk,
        memory: _memory,
        network: network,
        casemapping: casemapping,
        channelPrefixes: channelPrefixes,
        keepsHistory: _keepsHistory,
        onSaved: (changes) => _report(HistorySaved(server, changes)),
        onFailure: (code) => _report(SavingFailed(server, code)),
      ),
      _report,
    );
  }
}
