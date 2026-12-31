import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/calls.dart';

/// Where the sound of a call comes out.
enum SoundRoute { earpiece, speaker, wired, bluetooth }

@immutable
final class SoundDevice {
  const new(this.route, this.name, {required this.isUsed});

  final SoundRoute route;

  /// What a headset calls itself.
  final String name;
  final bool isUsed;
}

/// Tells the phone about the call, so that it goes on without a window, and
/// hears from the phone what happens to the sound.
///
/// The phone never learns the channel or the server, since it shows what we
/// tell it on the lock screen.
final class CallPhone {
  new(this._calls) {
    _channel.setMethodCallHandler(_answer);
    _calls.current.addListener(_follow);
  }

  static const _channel = OptionalMethodChannel('world.obby.mobile/call');

  /// A short sound that tells the reader that the others hear them again.
  static void playReturn() => unawaited(_channel.invokeMethod('playReturn'));

  /// The phone goes dark by itself while nobody touches it.
  static void keepScreenOn({required bool isOn}) =>
      unawaited(_channel.invokeMethod('keepScreenOn', isOn));

  /// iOS shares the screen from a second app inside of ours, which we lack.
  static bool get canShareScreen => defaultTargetPlatform == .android;

  /// Android wants to see that we capture the screen before we do.
  static Future<void> announceScreen() =>
      _channel.invokeMethod('announceScreen');

  /// Tells us when the reader ends it outside of the app.
  static Future<void> watchScreen(String trackId) =>
      _channel.invokeMethod('watchScreen', trackId);

  /// Whether we may open the camera again, as soon as no app uses it. Android
  /// hangs when two of them fight for it.
  static Future<bool> awaitCamera() async =>
      await _channel.invokeMethod<bool>('awaitCamera') ?? true;

  /// Lets WebRTC open the microphone. On Android it tries that once by itself,
  /// maybe before the reader allowed it, and then never again.
  static Future<void> prepareMicrophone() =>
      _channel.invokeMethod('prepareMicrophone');

  /// Whether Android would ask for the microphone again after the reader said
  /// no. iOS asks only once.
  static Future<bool> asksForMicrophone() async =>
      await _channel.invokeMethod<bool>('asksForMicrophone') ?? false;

  /// Opens what the system lets this app do.
  static void openSettings() =>
      unawaited(_channel.invokeMethod('openSettings'));

  final Calls _calls;
  Call? _call;
  bool _isMicrophoneTaken = false;

  /// The words the phone shows, in the language of the reader.
  ({String title, String leave, String camera, String screen}) words = (
    title: '',
    leave: '',
    camera: '',
    screen: '',
  );

  /// Empty where the phone alone decides.
  ValueListenable<List<SoundDevice>> get devices => _devices;
  final ValueNotifier<List<SoundDevice>> _devices = ValueNotifier(const []);

  void playThrough(SoundRoute route) =>
      unawaited(_channel.invokeMethod('playThrough', route.name));

  void _follow() {
    final before = _call;
    if (before != null) _changesOf(before).removeListener(_tell);
    final call = _call = _calls.current.value;
    if (call != null) {
      _changesOf(call).addListener(_tell);
      call.sound.isTaken = _isMicrophoneTaken;
    }
    _tell();
  }

  Listenable _changesOf(Call call) =>
      Listenable.merge([call.phase, call.sound.now, call.picture.now]);

  void _tell() {
    final call = _call;
    final isRunning = switch (call?.phase.value) {
      CallJoining() || CallRunning() || CallReturning() => true,
      CallNeedsConsent() || CallOver() || null => false,
    };
    unawaited(
      isRunning
          ? _channel.invokeMethod('show', {
              'title': words.title,
              'leave': words.leave,
              'status': switch (call!.picture.now.value) {
                (source: .camera, state: .on, stream: _) => words.camera,
                (source: .screen, state: .on, stream: _) => words.screen,
                _ => null,
              },
              'isMicrophoneOn': call.sound.wish != null,
              'isCameraOn': call.picture.wish == .camera,
              'sharesScreen': call.picture.wish == .screen,
              // The reader answers one question after the other.
              'mayAsk':
                  call.phase.value is CallRunning &&
                  !call.sound.isUndecided &&
                  !call.picture.isUndecided,
            })
          : _channel.invokeMethod('hide'),
    );
  }

  Future<void> _answer(MethodCall message) async {
    switch (message.method) {
      case 'leave':
        _calls.leave();
      case 'mute':
        _call?.sound.wish = message.arguments as bool ? null : .microphone;
      case 'microphoneTaken':
        _isMicrophoneTaken = message.arguments as bool;
        _call?.sound.isTaken = _isMicrophoneTaken;
      case 'screenStopped':
        if (_call case Call(:final picture) when picture.wish == .screen) {
          picture.wish = null;
        }
      case 'devices':
        _devices.value = [
          for (final device in message.arguments as List<Object?>)
            if (device case {
              'route': final String route,
              'name': final String name,
              'isUsed': final bool isUsed,
            })
              SoundDevice(.values.byName(route), name, isUsed: isUsed),
        ];
      case final unknown:
        throw MissingPluginException(unknown);
    }
  }
}
