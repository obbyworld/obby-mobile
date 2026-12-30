part of 'gate.dart';

/// One caller's share of a fetch.
final class GatedRequest {
  new _(this._transfer) {
    _transfer._callers++;
    // A caller that gave up may never look at the outcome.
    _file.future.ignore();
    unawaited(
      _transfer._result.future.then(
        (file) {
          if (!_file.isCompleted) _file.complete(file);
        },
        onError: (Object error, StackTrace stack) {
          if (!_file.isCompleted) _file.completeError(error, stack);
        },
      ),
    );
  }

  final _Transfer _transfer;
  final _file = Completer<GatedFile>();

  /// The file, or a [GateException].
  Future<GatedFile> get file => _file.future;

  /// Gives up. The download stops once nobody else waits for it.
  void cancel() {
    if (_file.isCompleted) return;
    _file.completeError(const GateException(GateFailure.cancelled));
    if (--_transfer._callers == 0) _transfer.stop(GateFailure.cancelled);
  }
}

/// A fetch that every caller of the same address shares.
class _Transfer {
  new(this.url);

  final TrustedUrl url;
  final _result = Completer<GatedFile>();
  final _stopped = Completer<Never>();
  Timer? _deadline;
  int _callers = 0;

  bool get isStopped => _stopped.isCompleted;

  /// Completes when the transfer is over, whatever came out of it.
  Future<void> get settled =>
      _result.future.then<void>((_) {}, onError: (Object _) {});

  void run(Future<GatedFile> Function(_Transfer transfer) load) {
    _stopped.future.ignore();
    _result.complete(load(this));
  }

  void stop(GateFailure reason) {
    if (!isStopped) _stopped.completeError(GateException(reason));
  }

  /// Waits for [work], or fails as soon as the transfer is stopped or [limit]
  /// has passed.
  Future<T> wait<T>(Future<T> work, {Duration? limit}) async {
    final timer = limit == null
        ? null
        : Timer(limit, () => stop(GateFailure.timedOut));
    try {
      return await Future.any([_stopped.future, work]);
    } finally {
      timer?.cancel();
    }
  }

  void finishWithin(Duration limit) {
    _deadline?.cancel();
    _deadline = Timer(limit, () => stop(GateFailure.timedOut));
  }

  void end() => _deadline?.cancel();
}

/// Lets a few transfers run at a time, and fewer to the same host.
class _Slots {
  static const _most = 6;
  static const _mostPerHost = 2;

  final _busy = <String, int>{};
  final _waiting = <({String host, Completer<void> turn})>[];
  int _taken = 0;

  Future<void> take(String host, _Transfer transfer) async {
    final turn = Completer<void>();
    final place = (host: host, turn: turn);
    _waiting.add(place);
    _next();
    try {
      await transfer.wait(turn.future);
    } on GateException {
      if (!_waiting.remove(place)) release(host);
      rethrow;
    }
  }

  void release(String host) {
    _taken--;
    _busy.update(host, (count) => count - 1);
    if (_busy[host] == 0) _busy.remove(host);
    _next();
  }

  void _next() {
    for (final place in [..._waiting]) {
      if (_taken == _most) return;
      if ((_busy[place.host] ?? 0) == _mostPerHost) continue;
      _waiting.remove(place);
      _taken++;
      _busy.update(place.host, (count) => count + 1, ifAbsent: () => 1);
      place.turn.complete();
    }
  }
}
