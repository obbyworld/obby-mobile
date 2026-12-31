import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:record/record.dart';

/// What the microphone hears, until [stop].
///
/// It is AAC in ADTS, which both systems write and every client we know plays.
/// It needs no index at its end, so what is there is always whole.
final class VoiceRecording extends ChangeNotifier {
  new _(this._recorder, Stream<Uint8List> sound) {
    _subscriptions = [
      sound.listen(
        (part) {
          _length.start();
          _sound.add(part);
        },
        onError: _end,
        onDone: _end,
      ),
      _recorder.onAmplitudeChanged(_step).listen(_measure, onError: _end),
      // The system pauses it for a phone call, and when a headset goes away.
      _recorder
          .onStateChanged()
          .where((state) => state != RecordState.record)
          .listen(_end, onError: _end),
    ];
  }

  /// How its files end, without the dot.
  static const ending = 'aac';

  static const _step = Duration(milliseconds: 100);
  static const _quietest = -50.0;

  final AudioRecorder _recorder;
  late final List<StreamSubscription<void>> _subscriptions;
  final _sound = BytesBuilder(copy: false);
  final Stopwatch _length = clock.stopwatch();
  final _ended = Completer<void>();

  Duration get length => _length.elapsed;

  /// How loud it was, once for each step of its length, from 0 to 1.
  final List<double> levels = [];

  /// Completes when the system ends it. What it heard until then is there.
  Future<void> get ended => _ended.future;
  bool get isOver => _ended.isCompleted;

  /// Null when the reader does not allow it. The system asks them once.
  ///
  /// Throws a [PlatformException] when there is no microphone to use.
  static Future<VoiceRecording?> start() async {
    final recorder = AudioRecorder();
    VoiceRecording? recording;
    try {
      if (await recorder.hasPermission()) {
        recording = VoiceRecording._(
          recorder,
          await recorder.startStream(
            const RecordConfig(numChannels: 1, bitRate: 64000),
          ),
        );
      }
    } finally {
      if (recording == null) await recorder.dispose();
    }
    return recording;
  }

  void _measure(Amplitude amplitude) {
    levels.add((1 - amplitude.current / _quietest).clamp(0, 1));
    notifyListeners();
  }

  void _end([Object? _]) {
    _length.stop();
    if (!_ended.isCompleted) _ended.complete();
  }

  /// Null when nothing was heard. What it heard stays in the memory.
  ///
  /// Throws a [FileSystemException] without enough room.
  Future<ReceivedFile?> save() async {
    await stop();
    if (_sound.isEmpty) return null;
    final folder = await Directory.systemTemp.createTemp(copyFolder);
    final name = '$voiceMessage-${timeForName()}.$ending';
    final file = File('${folder.path}/$name');
    try {
      return (file: await file.writeAsBytes(_sound.toBytes()), name: null);
    } on FileSystemException {
      await folder.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> stop() => _stopped;
  late final Future<void> _stopped = _stop();

  Future<void> _stop() async {
    _end();
    try {
      await _recorder.stop();
      // Else the speaker of an iPhone stays in the mode for calls.
      await _recorder.ios?.setAudioSessionCategory(
        category: .playback,
        options: const [],
      );
    } on PlatformException {
      // What it heard until now is all there is.
    }
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _recorder.dispose();
  }
}
