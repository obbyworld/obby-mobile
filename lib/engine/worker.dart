import 'dart:async';
import 'dart:isolate';

import 'package:drift/isolate.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/engine/chat_saver.dart' show SavingRules;
import 'package:obby_mobile/engine/chat_timeline.dart' show ifReadable;
import 'package:obby_mobile/engine/connection.dart';
import 'package:obby_mobile/engine/saved_chats.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

typedef WorkerStart = ({
  SendPort reports,
  HistoryPorts disk,
  HistoryPorts memory,
  SavingRules rules,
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
    rules: start.rules,
  );
  calls.listen((call) => worker.handle(call as WorkerCall));
  start.reports.send(calls.sendPort);
}

final class _Worker {
  new(
    this._report, {
    required this._disk,
    required this._memory,
    required this._rules,
  });

  final void Function(WorkerReport report) _report;
  final HistoryStore _disk;
  final HistoryStore _memory;
  SavingRules _rules;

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
      case Reopen(:final server, :final nick, :final done):
        _with(server, (connection) async {
          await connection?.reopen(nick, disk: _disk, memory: _memory);
          done.send(null);
        }, answer: done);
      case Remove(:final server, :final quit, :final done):
        _with(server, (connection) async {
          await connection?.close(quit);
          done.send(null);
        }, answer: done);
        unawaited(_connections.remove(server));
      case FinishSaving(:final server, :final done):
        _with(server, (connection) async {
          if (connection == null) return done.send(null);
          // What the engine said just now is still on its way to the saver.
          await Future<void>.delayed(Duration.zero);
          connection.saver.whenSaved(() => done.send(null));
        }, answer: done);
      case CheckLinks(:final only):
        for (final server in only == null ? _connections.keys : [only]) {
          _with(server, (connection) => connection?.checkLink());
        }
      case ChangeRules(:final rules):
        _rules = rules;
        for (final server in _connections.keys) {
          _with(server, (connection) => connection?.changeRules(rules));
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
    }
    final missedOwner = setUp.isLoginKnown
        ? await _takeHistoryAlong(setUp)
        : null;
    final (:chats, :caughtUpMs) = await savedChatsOf(
      setUp,
      disk: _disk,
      memory: _memory,
    );
    return Connection(
      setUp,
      _report,
      chats: chats,
      caughtUpMs: caughtUpMs,
      disk: _disk,
      memory: _memory,
      inMemory: {
        for (final chat in await _memory.read.summaries(setUp.savedAt))
          chat.target,
      },
      missedOwner: missedOwner,
      rules: _rules,
      // It may have changed them after we were asked for the new one.
      keys: known?.newestKeys ?? setUp.encryptionKeys,
    );
  }

  /// Moves the chats of another network here. Returns that one when the disk
  /// refuses to.
  Future<NetworkKey?> _takeHistoryAlong(SetUp setUp) async {
    final SetUp(:historyFrom, :network, :engine) = setUp;
    if (historyFrom == null || (await _chatsOf(network)).isNotEmpty) {
      return null;
    }
    final chats = await _chatsOf(historyFrom);
    if (chats.isEmpty) return null;
    await _memory.write.moveHistory(historyFrom, network);
    NetworkKey? missedOwner;
    try {
      await _disk.write.moveHistory(historyFrom, network);
    } on DriftRemoteException {
      missedOwner = historyFrom;
    }
    _report(
      HistorySaved(engine, [
        for (final target in chats)
          (
            chat: (network: network, target: target),
            added: const [],
            edited: const [],
          ),
      ], null),
    );
    return missedOwner;
  }

  Future<Set<String>> _chatsOf(NetworkKey network) async => {
    for (final history in [_disk, _memory])
      for (final chat
          in await ifReadable(history.read.summaries(network)) ??
              const <ChatSummary>[])
        chat.target,
  };
}
