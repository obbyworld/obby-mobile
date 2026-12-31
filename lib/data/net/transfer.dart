part of 'gate.dart';

/// Tells how much of a file is here. Not every host says how large it is.
typedef OnProgress = void Function(int received, int? total);

/// A fetch that every caller of the same address shares.
class _Transfer {
  new(this.url);

  final TrustedUrl url;
  final _result = Completer<GatedFile>();
  final _stopped = Completer<Never>();
  final _watchers = <OnProgress>[];
  int _callers = 0;
  Timer? _deadline;

  /// Gives another caller the file, or a [GateException].
  Future<GatedFile> join(OnProgress? onProgress) {
    _callers++;
    if (onProgress != null) _watchers.add(onProgress);
    return _result.future;
  }

  void leave() {
    if (--_callers == 0) stop(GateFailure.cancelled);
  }

  void tell(int received, int? total) {
    for (final watcher in _watchers) {
      watcher(received, total);
    }
  }

  bool get isStopped => _stopped.isCompleted;

  /// Fails when it was stopped during work that has to come to its end.
  Future<void> get goesOn async {
    if (isStopped) await _stopped.future;
  }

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
