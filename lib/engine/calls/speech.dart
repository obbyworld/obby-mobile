import 'dart:async';

import 'package:clock/clock.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';

/// Tells the others while we speak, since only we hear our microphone alone.
/// It also notices when the microphone gives us nothing, not even silence.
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

  /// How often we find nothing new, for 5 seconds in all. We count, since a
  /// phone that sleeps records nothing while its clock goes on.
  static const _patience = 20;

  final OwnTrack _sound;
  final void Function(VoiceSignal signal) _say;
  Timer? _timer;
  DateTime? _lastHeard;
  num? _length;
  int _misses = 0;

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
    _timer = _length = null;
    _misses = 0;
    if (_lastHeard == null) return;
    _lastHeard = null;
    _say(const VoiceSignalSilent());
  }

  Future<void> _listen() async {
    final timer = _timer;
    final heard = await _sound.link?.listen().onError(
      // The connection may be over by then.
      (_, _) => (loudness: 0, length: _length ?? 0),
      test: isMediaFailure,
    );
    if (heard == null || timer != _timer) return;
    final (:loudness, :length) = heard;
    _misses = length == _length ? _misses + 1 : 0;
    _length = length;
    if (_misses >= _patience) return _sound.giveUp();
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
