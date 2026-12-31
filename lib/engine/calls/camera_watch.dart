import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';

/// Notices when the system takes the camera away, which it does without a word
/// for another app or while we are in the background.
final class CameraWatch {
  new(this._picture) {
    _picture.now.addListener(_onPicture);
  }

  static const _between = Duration(seconds: 1);

  final OwnTrack _picture;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  num? _lastCount;

  void _onPicture() {
    final (:source, :state, stream: _) = _picture.now.value;
    final isRunning = source == .camera && (state == .on || state == .taken);
    if (isRunning == (_timer != null)) return;
    if (isRunning) {
      _timer = Timer.periodic(_between, (_) => unawaited(_look()));
      _lifecycle = AppLifecycleListener(onResume: _onResume);
    } else {
      _timer?.cancel();
      _lifecycle?.dispose();
      _timer = _lifecycle = _lastCount = null;
      _picture.isTaken = false;
    }
  }

  /// Android closes a camera that another app takes, while iOS starts it again.
  void _onResume() {
    if (_picture.isTaken && defaultTargetPlatform == .android) {
      _picture.captureAgain();
    }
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
