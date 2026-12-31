import 'dart:async';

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

  final OwnTrack _picture;
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  num? _lastCount;

  void _onPicture() {
    final (:source, :state, stream: _) = _picture.now.value;
    final isRunning = source == .camera && (state == .on || state == .taken);
    if (isRunning == (_timer != null)) return;
    if (isRunning) {
      _timer = Timer.periodic(_between, (_) => unawaited(_look()));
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
      // A small window over other apps.
      case .inactive:
        break;
      case .hidden || .paused || .detached:
        _picture.isOutOfSight = true;
    }
  }

  Future<void> _comeBack() async {
    // Android closes a camera that another app takes, and iOS starts it again.
    final isClosed = _picture.isTaken && defaultTargetPlatform == .android;
    if (!_picture.isOutOfSight && !isClosed) return;
    final isFree =
        _picture.wish != .camera ||
        _picture.isTooLate ||
        await CallPhone.awaitCamera();
    if (WidgetsBinding.instance.lifecycleState != .resumed) return;
    if (!isFree && _picture.wish == .camera) _picture.giveUp();
    _picture.isOutOfSight = false;
    if (_picture.isTaken) _picture.captureAgain();
  }

  Future<void> _look() async {
    final count = await _picture.link?.countPictures().onError(
      // The connection may be over by then.
      (_, _) => null,
      test: isMediaFailure,
    );
    if (count == null || _timer == null) return;
    // It takes a moment until the first one.
    _picture.isTaken = count == _lastCount && count > 0;
    _lastCount = count;
  }
}
