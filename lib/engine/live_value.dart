import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:obby_client/types.dart';

/// A value of the engine that is read again after it changed, at most once for
/// each frame. While the app shows nothing, there are no frames and no reads.
final class LiveValue<T> extends ValueNotifier<T> {
  new(super._value, this._read) : _onListen = null;

  /// It may be out of date until somebody listens, which [_onListen] hears of.
  new _ofUse(super._value, this._read, void Function() this._onListen);

  /// Returns null when there is nothing to read from.
  final Future<T?> Function() _read;
  final void Function()? _onListen;
  bool get isUsed => hasListeners;
  bool _isReading = false;
  bool _isStale = false;
  bool _isDisposed = false;
  final List<T Function(T before)> _changes = [];

  /// So many changes cost as much as to read everything again.
  static const _mostChanges = 500;

  void markStale() {
    _isStale = true;
    _readIfNeeded();
  }

  /// Follows a change that is known exactly, without reading everything again.
  /// All changes until the next frame show together.
  void change(T Function(T before) change) {
    if (_isStale || _isReading || !hasListeners) return markStale();
    if (_changes.length == _mostChanges) {
      _changes.clear();
      return markStale();
    }
    _changes.add(change);
    if (_changes.length > 1) return;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      final changes = [..._changes];
      _changes.clear();
      // What is being read has them already.
      if (_isDisposed || _isReading) return;
      value = changes.fold(value, (before, change) => change(before));
    });
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _onListen?.call();
    _readIfNeeded();
  }

  void _readIfNeeded() {
    if (_isDisposed || _isReading || !_isStale) return;
    if (hasListeners || _onListen == null) unawaited(_readAgain());
  }

  Future<void> _readAgain() async {
    _isReading = true;
    _isStale = false;
    var next = value;
    try {
      if (await _read() case final T fresh) next = fresh;
    } finally {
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
    super.dispose();
  }
}

/// Live values by name, which are only read while somebody listens. Some that
/// nobody listens to stay, so a row that scrolls back shows its value at once.
final class LiveValues<T> {
  new(this._initial, this._read);

  final T _initial;
  final Future<T?> Function(CaseFolded name) _read;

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
    });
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

  void change(CaseFolded name, T Function(T before) change) {
    for (final (name: known, :value) in _all) {
      if (known == name) value.change(change);
    }
  }

  void changeAll(T Function(T before) change) {
    for (final (name: _, :value) in _all) {
      value.change(change);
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
