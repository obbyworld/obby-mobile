import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/in_order.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';

enum CaptureSource { microphone, camera, screen }

enum CaptureState {
  off,
  starting,

  /// It leaves the phone.
  on,

  /// The reader or the system does not allow it.
  denied,

  /// It is missing, broken or used by another app.
  failed,
}

/// What we capture, tried to, or will once there is a link. The stream is there
/// while it runs.
typedef Captured = ({
  CaptureSource? source,
  CaptureState state,
  MediaStream? stream,
});

/// Our sound or our picture in a call. It captures only while the reader wants
/// it and there is a link that takes it.
final class OwnTrack {
  new(this._kind, this._values, this._say, {this._wish});

  final RTCRtpMediaType _kind;
  final ValueStore _values;
  final void Function(VoiceSignal signal) _say;

  ValueListenable<Captured> get now => _now;
  final ValueNotifier<Captured> _now = ValueNotifier(_nothing);
  static const Captured _nothing = (source: null, state: .off, stream: null);

  /// What the reader turned on. It stays while the connection is away.
  CaptureSource? get wish => _wish;
  CaptureSource? _wish;
  set wish(CaptureSource? wish) {
    if (wish == _wish) return;
    _wish = wish;
    _change();
  }

  /// The reader has seen why it does not run.
  void forgetProblem() => _now.value = _nothing;

  /// Where it goes, or null while nothing may be captured.
  MediaLink? get link => _link;
  MediaLink? _link;
  set link(MediaLink? link) {
    if (link == _link) return;
    _link = link;
    // Only the reader can share the screen again.
    if (link == null && _wish == .screen) _wish = null;
    _told = _kind == .RTCRtpMediaTypeAudio ? .microphone : null;
    _change();
  }

  /// What the others may think we send.
  CaptureSource? _told;
  MediaStream? _stream;
  bool _isDone = true;
  Future<void> _steps = Future.value();

  /// Stops at once, also while an earlier step waits for the reader or the
  /// system. The next step then starts what is wanted now.
  void _change() {
    _isDone = false;
    _stop();
    _steps = inOrder(_steps, _update);
  }

  void _stop() {
    if (_stream case final stream?) _drop(stream);
    _stream = null;
  }

  Future<void> _update() async {
    if (_isDone) return;
    _isDone = true;
    final (link, wish) = (_link, _wish);
    if (link == null) {
      _now.value = (source: wish, state: .off, stream: null);
      return;
    }
    try {
      await link.send(_kind, null);
      if (!_isDone) return;
      if (_told case final told? when told != wish) _tell(told, .off);
      if (wish == null) {
        _now.value = _nothing;
        return;
      }
      _now.value = (source: wish, state: .starting, stream: null);
      final stream = await _capture(wish);
      if (!_isDone) return _drop(stream);
      _stream = stream;
      await link.send(_kind, stream.getTracks().single);
      if (!_isDone) return;
      _now.value = (source: wish, state: .on, stream: stream);
      _tell(wish, .on);
    } on Object catch (error) {
      if (!isMediaFailure(error)) rethrow;
      if (!_isDone) return;
      _stop();
      _wish = null;
      final isDenied = '$error'.contains('NotAllowedError');
      _now.value = (
        source: wish,
        state: isDenied ? .denied : .failed,
        stream: null,
      );
      if (_told case final told?) _tell(told, .off);
    }
  }

  static void _drop(MediaStream stream) {
    for (final track in stream.getTracks()) {
      unawaited(track.stop());
    }
    unawaited(stream.dispose());
  }

  Future<MediaStream> _capture(CaptureSource source) => switch (source) {
    .microphone => navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': _values.of(Setting.echoCancellation).value,
        'noiseSuppression': _values.of(Setting.noiseSuppression).value,
        'autoGainControl': _values.of(Setting.autoGain).value,
      },
    }),
    .camera => navigator.mediaDevices.getUserMedia({
      'video': {
        'facingMode': switch (_values.of(Setting.cameraFacing).value) {
          .front => 'user',
          .back => 'environment',
        },
        'width': 1280,
        'height': 720,
        'frameRate': 30,
      },
    }),
    .screen => navigator.mediaDevices.getDisplayMedia({'video': true}),
  };

  void _tell(CaptureSource source, OnOff state) {
    _told = state == .on ? source : null;
    _say(switch (source) {
      .microphone => VoiceSignalMic(state: state),
      .camera => VoiceSignalVideo(state: state),
      .screen => VoiceSignalScreen(state: state),
    });
  }
}
