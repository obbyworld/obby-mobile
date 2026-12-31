import 'dart:async';

import 'package:clock/clock.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';

/// Tells the others while we speak, since only we hear our microphone alone.
final class Speech {
  new(this._sound, this._say) {
    _sound.now.addListener(_onSound);
  }

  static const _between = Duration(milliseconds: 250);

  /// The pause between two sentences, and at the same time a limit to what we
  /// send.
  static const _pause = Duration(seconds: 2);

  /// Someone who talks is well above this, and a quiet room well below.
  static const _threshold = 0.02;

  final OwnTrack _sound;
  final void Function(VoiceSignal signal) _say;
  Timer? _timer;
  DateTime? _lastHeard;

  void _onSound() {
    final isOn = _sound.now.value.state == .on;
    if (isOn == (_timer != null)) return;
    if (isOn) {
      _timer = Timer.periodic(_between, (_) => unawaited(_listen()));
    } else {
      stop();
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_lastHeard == null) return;
    _lastHeard = null;
    _say(const VoiceSignalSilent());
  }

  Future<void> _listen() async {
    final loudness = await _sound.link?.loudness().onError(
      // The connection may be over by then.
      (_, _) => 0,
      test: isMediaFailure,
    );
    if (loudness == null || _timer == null) return;
    if (loudness > _threshold) {
      if (_lastHeard == null) _say(const VoiceSignalSpeaking());
      _lastHeard = clock.now();
    } else if (_lastHeard case final last?
        when clock.now().difference(last) > _pause) {
      _lastHeard = null;
      _say(const VoiceSignalSilent());
    }
  }
}
