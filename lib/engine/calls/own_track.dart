import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/in_order.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';

enum CaptureSource { microphone, camera, screen }

enum CaptureState {
  off,
  starting,

  /// It leaves the phone.
  on,

  /// The system gave it to someone else, so nothing leaves the phone.
  taken,

  /// It waits for the reader to come back to the app, so nothing leaves the
  /// phone.
  away,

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
    _deadline = null;
    _change();
  }

  /// Whether the system may still have to ask the reader.
  bool get isUndecided => switch (_now.value.state) {
    .off => _wish != null,
    .starting => true,
    .on || .taken || .away || .denied || .failed => false,
  };

  /// Without a tap, so only while it is not too late.
  void captureAgain() => isTooLate ? giveUp() : _change();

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

  /// How long we wait for a microphone or a camera that was taken away. After
  /// that the reader has to turn it on again.
  static const patience = Duration(seconds: 30);

  /// Whether the system gave the microphone or the camera to someone else.
  bool get isTaken => _isTaken;
  set isTaken(bool isTaken) {
    if (isTaken == _isTaken) return;
    _isTaken = isTaken;
    if (_now.value case (:final source?, state: .on || .taken, :final stream?)
        when source != .screen) {
      isTooLate ? giveUp() : _send(source, stream);
    }
  }

  bool _isTaken = false;

  /// Whether nobody sees the app. Nothing films then.
  bool get isOutOfSight => _isOutOfSight;
  bool _isOutOfSight = false;
  set isOutOfSight(bool isOutOfSight) {
    if (isOutOfSight == _isOutOfSight) return;
    _isOutOfSight = isOutOfSight;
    if (_wish != .camera) return;
    if (isOutOfSight) {
      _deadline ??= clock.now().add(patience);
      _change();
    } else {
      captureAgain();
    }
  }

  Timer? _giveUp;

  /// Until when it may go on without a tap, while it is taken or away.
  DateTime? _deadline;

  /// The clock of a timer stands still while the phone sleeps.
  bool get isTooLate => _deadline?.isBefore(clock.now()) ?? false;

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
    _giveUp?.cancel();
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
      final isAway = _isOutOfSight && wish == .camera;
      if (_told case final told? when told != wish || isAway) _tell(told, .off);
      if (wish == null || isAway) {
        _now.value = (source: wish, state: isAway ? .away : .off, stream: null);
        return;
      }
      _now.value = (source: wish, state: .starting, stream: null);
      final stream = await _capture(wish);
      if (!_isDone) return _drop(stream);
      _stream = stream;
      await link.send(_kind, stream.getTracks().single);
      if (!_isDone) return;
      _send(wish, stream);
    } on Object catch (error) {
      if (!isMediaFailure(error)) rethrow;
      if (!_isDone) return;
      _fail('$error'.contains('NotAllowedError') ? .denied : .failed);
    }
  }

  /// Lets [stream] leave the phone, or nothing while it is taken.
  void _send(CaptureSource source, MediaStream stream) {
    final isTaken = _isTaken && source != .screen;
    stream.getTracks().single.enabled = !isTaken;
    _giveUp?.cancel();
    _deadline = isTaken ? _deadline ?? clock.now().add(patience) : null;
    if (isTaken) _giveUp = Timer(patience, giveUp);
    _now.value = (
      source: source,
      state: isTaken ? .taken : .on,
      stream: stream,
    );
    _tell(source, isTaken ? .off : .on);
  }

  /// The reader has to turn it on again.
  void giveUp() => _fail(.failed);

  void _fail(CaptureState state) {
    final source = _wish;
    _stop();
    _wish = _deadline = null;
    _now.value = (source: source, state: state, stream: null);
    if (_told case final told?) _tell(told, .off);
    if (_link case final link?) {
      _steps = inOrder(
        _steps,
        // The connection may be over by then.
        () => link.send(_kind, null).onError((_, _) {}, test: isMediaFailure),
      );
    }
  }

  static void _drop(MediaStream stream) {
    for (final track in stream.getTracks()) {
      unawaited(track.stop());
    }
    unawaited(stream.dispose());
  }

  Future<MediaStream> _capture(CaptureSource source) => switch (source) {
    .microphone => _captureMicrophone(),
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
    .screen => _captureScreen(),
  };

  Future<MediaStream> _captureMicrophone() async {
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': _values.of(Setting.echoCancellation).value,
        'noiseSuppression': _values.of(Setting.noiseSuppression).value,
        'autoGainControl': _values.of(Setting.autoGain).value,
      },
    });
    await CallPhone.prepareMicrophone();
    return stream;
  }

  Future<MediaStream> _captureScreen() async {
    // The helper of the plugin throws on Linux, where our tests run too.
    final isAllowed = await WebRTC.invokeMethod<bool, void>(
      'requestCapturePermission',
    );
    // The call may be over by the time the reader answers.
    if (isAllowed != true || !_isDone) {
      throw PlatformException(code: 'NotAllowedError');
    }
    await CallPhone.announceScreen();
    final stream = await navigator.mediaDevices.getDisplayMedia({
      'video': true,
    });
    try {
      await CallPhone.watchScreen(stream.getTracks().single.id!);
    } on PlatformException {
      _drop(stream);
      rethrow;
    }
    return stream;
  }

  void _tell(CaptureSource source, OnOff state) {
    _told = state == .on ? source : null;
    _say(switch (source) {
      .microphone => VoiceSignalMic(state: state),
      .camera => VoiceSignalVideo(state: state),
      .screen => VoiceSignalScreen(state: state),
    });
  }
}
