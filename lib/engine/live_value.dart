import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:obby_client/types.dart';

/// A value of the engine that is read again after it changed, at most once for
/// each frame. While the app shows nothing, there are no frames and no reads.
final class LiveValue<T> extends ValueNotifier<T> {
  new(super._value, this._read) : _onListen = null, _isLarge = false;

  /// It may be out of date until somebody listens, which [_onListen] hears of.
  new _ofUse(
    super._value,
    this._read,
    void Function() this._onListen, {
    required this._isLarge,
  });

  /// Returns null when there is nothing to read from.
  final Future<T?> Function() _read;
  final void Function()? _onListen;
  bool get isUsed => hasListeners;

  /// Something large that changes all the time, such as the members of a busy
  /// channel, would keep the worker from everything else. So it rests longer
  /// than it reads, and changes show within a second.
  final bool _isLarge;
  static const _longestRest = Duration(seconds: 1);
  Duration _rest = Duration.zero;
  final Stopwatch _sinceRead = Stopwatch();
  Timer? _nextRead;

  bool _isReading = false;
  bool _isStale = false;
  bool _isDisposed = false;

  void markStale() {
    _isStale = true;
    _readIfNeeded();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _onListen?.call();
    _readIfNeeded();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners || _onListen == null) return;
    _nextRead?.cancel();
    _nextRead = null;
  }

  void _readIfNeeded() {
    if (_isDisposed || _isReading || !_isStale || _nextRead != null) return;
    if (!hasListeners && _onListen != null) return;
    final rest = _rest - _sinceRead.elapsed;
    if (!_isLarge || rest <= Duration.zero) return unawaited(_readAgain());
    _nextRead = Timer(rest, () {
      _nextRead = null;
      _readIfNeeded();
    });
  }

  Future<void> _readAgain() async {
    _isReading = true;
    _isStale = false;
    var next = value;
    final reading = Stopwatch()..start();
    try {
      if (await _read() case final T fresh) next = fresh;
    } finally {
      _rest = reading.elapsed * 9;
      if (_rest > _longestRest) _rest = _longestRest;
      _sinceRead
        ..reset()
        ..start();
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        _isReading = false;
        if (_isDisposed) return;
        value = next;
        _readIfNeeded();
      });
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _nextRead?.cancel();
    super.dispose();
  }
}

/// Live values by name, which are only read while somebody listens. Some that
/// nobody listens to stay, so a row that scrolls back shows its value at once.
final class LiveValues<T> {
  new(this._initial, this._read, {this._areLarge = false});

  final T _initial;
  final Future<T?> Function(CaseFolded name) _read;
  final bool _areLarge;

  /// The latest one is the last. A name can have several, when somebody listens
  /// again to one that was dropped.
  final Set<({CaseFolded name, LiveValue<T> value})> _all = {};

  static const _mostUnused = 50;

  int get length => _all.length;

  ValueListenable<T> operator [](CaseFolded name) {
    for (final known in _all) {
      if (known.name == name) return known.value;
    }
    late final ({CaseFolded name, LiveValue<T> value}) added;
    final value = LiveValue._ofUse(_initial, () => _read(name), () {
      if (_all.add(added)) added.value.markStale();
    }, isLarge: _areLarge);
    added = (name: name, value: value..markStale());
    final unused = _all.where((it) => !it.value.isUsed).toList();
    _all
      ..removeAll(unused.take(max(0, unused.length - _mostUnused)))
      ..add(added);
    return value;
  }

  void markStale(CaseFolded name) {
    for (final (name: known, :value) in _all) {
      if (known == name) value.markStale();
    }
  }

  void markAllStale() {
    for (final (name: _, :value) in _all) {
      value.markStale();
    }
  }

  void dispose() {
    for (final (name: _, :value) in _all) {
      value.dispose();
    }
  }
}
