import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';

/// Turns the camera off while nobody sees the app, and notices when the system
/// gives it to another app, which it does without a word.
final class CameraWatch {
  new(this._picture) {
    _picture.now.addListener(_onPicture);
    _lifecycle = AppLifecycleListener(onStateChange: _onState);
  }

  static const _between = Duration(seconds: 1);

  /// How long a camera may take until its first picture.
  static const _patience = Duration(seconds: 5);

  final OwnTrack _picture;
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  late DateTime _start;
  bool _hasPicture = false;
  num? _lastCount;

  /// Whether we wait for a camera that another app uses.
  bool _isAsking = false;

  void _onPicture() {
    final (:source, :state, stream: _) = _picture.now.value;
    final isRunning = source == .camera && (state == .on || state == .taken);
    if (isRunning == (_timer != null)) return;
    if (isRunning) {
      _start = clock.now();
      _hasPicture = false;
      _timer = Timer.periodic(_between, (_) => unawaited(_look()));
      // The connection may still count the pictures of the camera before.
      unawaited(_look());
    } else {
      _timer?.cancel();
      _timer = _lastCount = null;
      _picture.isTaken = false;
    }
  }

  void stop() => _lifecycle.dispose();

  void _onState(AppLifecycleState state) {
    switch (state) {
      case .resumed:
        unawaited(_comeBack());
      // A small window over other apps, which can be all that comes back.
      case .inactive:
        if (_picture.isOutOfSight) unawaited(_comeBack());
      case .hidden || .paused || .detached:
        _picture.isOutOfSight = true;
    }
  }

  Future<void> _comeBack() async {
    // Android closes a camera that another app takes, and iOS starts it again.
    final isClosed = _picture.isTaken && defaultTargetPlatform == .android;
    if (_isAsking || !_picture.isOutOfSight && !isClosed) return;
    _isAsking = true;
    final isFree =
        _picture.wish != .camera ||
        _picture.isTooLate ||
        await CallPhone.awaitCamera();
    _isAsking = false;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != .resumed && state != .inactive) return;
    if (!isFree && _picture.wish == .camera) _picture.giveUp();
    _picture.isOutOfSight = false;
    if (_picture.isTaken) _picture.captureAgain();
  }

  Future<void> _look() async {
    final timer = _timer;
    final count = await _picture.link?.countPictures().onError(
      // The connection may be over by then.
      (_, _) => null,
      test: isMediaFailure,
    );
    if (timer != _timer) return;
    final before = _lastCount;
    final isNew = count != null && before != null && count > before;
    _lastCount = count ?? before ?? 0;
    if (isNew) _hasPicture = true;
    if (_hasPicture) {
      if (count != null) _picture.isTaken = !isNew;
    } else if (clock.now().difference(_start) >= _patience) {
      _picture.giveUp();
    }
  }
}
