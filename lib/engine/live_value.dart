import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// A value of the engine that is read again after it changed, at most once for
/// each frame. While the app shows nothing, there are no frames and no reads.
final class LiveValue<T extends Object> extends ValueNotifier<T> {
  new(super._value, this._read, {this._needsListener = false});

  /// Returns null when there is nothing to read from.
  final Future<T?> Function() _read;

  /// Whether it may be out of date until somebody listens.
  final bool _needsListener;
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
    _readIfNeeded();
  }

  void _readIfNeeded() {
    if (_isDisposed || _isReading || !_isStale) return;
    if (hasListeners || !_needsListener) unawaited(_readAgain());
  }

  Future<void> _readAgain() async {
    _isReading = true;
    _isStale = false;
    final fresh = await _read();
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _isReading = false;
      if (_isDisposed) return;
      if (fresh != null) value = fresh;
      _readIfNeeded();
    });
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
