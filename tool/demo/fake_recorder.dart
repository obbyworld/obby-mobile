import 'dart:async';

import 'package:flutter/services.dart';
import 'package:record_platform_interface/record_platform_interface.dart';

/// Stands in for the microphone.
final class FakeRecorder extends RecordPlatform {
  bool isAllowed = true;
  bool hasMicrophone = true;

  /// What it waits for before it records, such as a slow headset.
  Future<void> readiness = Future.value();

  /// What the last recording was asked to be.
  late RecordConfig config;

  /// How many recorders were opened and not closed.
  int alive = 0;

  /// How many of them have recorded.
  int started = 0;
  double loudness = -20;

  StreamController<Uint8List>? _sound;
  final _states = StreamController<RecordState>.broadcast();

  bool get isOn => _sound != null;

  /// One frame of silence, as an encoder writes it.
  static final Uint8List frame = Uint8List.fromList([
    ...[0xff, 0xf1, 0x50, 0x40, 0x01, 0x7f, 0xfc],
    ...[0x01, 0x18, 0x20, 0x07],
  ]);

  void hear() => _sound!.add(frame);

  /// The system takes the microphone, for a phone call.
  void interrupt() => _states.add(RecordState.pause);

  /// The system loses the microphone.
  void fail() => _sound!.addError(PlatformException(code: 'record'));

  @override
  Future<void> create(String recorderId) async => alive++;

  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      isAllowed;

  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async {
    this.config = config;
    await readiness;
    started++;
    if (!hasMicrophone) throw PlatformException(code: 'record');
    return (_sound = StreamController()).stream;
  }

  @override
  Future<String?> stop(String recorderId) async {
    unawaited(_sound?.close());
    _sound = null;
    return null;
  }

  @override
  Future<void> dispose(String recorderId) async => alive--;

  @override
  Future<bool> isRecording(String recorderId) async => isOn;

  @override
  Future<Amplitude> getAmplitude(String recorderId) async =>
      Amplitude(current: loudness, max: 0);

  @override
  Stream<RecordState> onStateChanged(String recorderId) => _states.stream;

  @override
  Future<void> start(
    String recorderId,
    RecordConfig config, {
    required String path,
  }) => throw UnimplementedError();

  @override
  Future<void> pause(String recorderId) => throw UnimplementedError();

  @override
  Future<void> resume(String recorderId) => throw UnimplementedError();

  @override
  Future<bool> isPaused(String recorderId) => throw UnimplementedError();

  @override
  Future<bool> isEncoderSupported(String recorderId, AudioEncoder encoder) =>
      throw UnimplementedError();

  @override
  Future<List<InputDevice>> listInputDevices(String recorderId) =>
      throw UnimplementedError();

  @override
  Future<void> cancel(String recorderId) => throw UnimplementedError();

  @override
  void setOnConfigChanged(
    String recorderId,
    void Function(RecordConfig config)? handler,
  ) {}
}
