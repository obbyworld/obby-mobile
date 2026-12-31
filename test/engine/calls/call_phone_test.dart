import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';

import 'call_stage.dart';

/// Plays the native half.
final class _PlayedPhone {
  new(this._tester) {
    _tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      heard.add(call);
      return null;
    });
  }

  static const _channel = MethodChannel('world.obby.mobile/call');

  final WidgetTester _tester;
  final List<MethodCall> heard = [];

  Map<Object?, Object?> get shown =>
      heard.last.arguments as Map<Object?, Object?>;

  Future<void> say(String method, [Object? arguments]) =>
      _tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        null,
      );
}

void main() {
  testWidgets('the phone knows of the call from the tap until its end', (
    tester,
  ) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester);
    expect(phone.heard, isEmpty);
    stage.calls.join(stage.session, callChannel);
    expect(phone.heard.last.method, 'show');
    await stage.settle();
    await stage.hearEnd(const CallEndKicked(by: 'ops'));
    expect(phone.heard.last.method, 'hide');
  });

  testWidgets('the phone never learns where the call is', (tester) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    expect(phone.shown.keys, {
      'title',
      'leave',
      'isMicrophoneOn',
      'isCameraOn',
    });
    expect('${phone.heard}', isNot(contains('talk')));
  });

  testWidgets('nothing runs on the phone while we ask the reader', (
    tester,
  ) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester, hasRelay: false);
    await stage.join();
    expect(phone.heard.last.method, 'hide');
    await stage.consent();
    expect(phone.heard.last.method, 'show');
  });

  testWidgets('the phone keeps the call while it comes back', (tester) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await stage.settle();
    phone.heard.clear();
    await stage.hearEnd(const CallEndDisconnected());
    await stage.hearThatWeAreInTheChannel();
    await stage.connect();
    expect(phone.heard, isNotEmpty);
    for (final MethodCall(:method, :arguments) in phone.heard) {
      expect(method, 'show');
      expect(arguments, containsPair('isCameraOn', true));
    }
    stage.calls.leave();
  });

  testWidgets('leaving from the lock screen leaves', (tester) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await phone.say('leave');
    await stage.settle();
    expect(stage.calls.current.value, isNull);
    expect(stage.said.last, const VoiceSignalLeave());
    expect(stage.webRtc.captured, isEmpty);
  });

  testWidgets('muting on the lock screen mutes', (tester) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await phone.say('mute', true);
    await stage.settle();
    expect(stage.webRtc.sent, isEmpty);
    expect(phone.shown, containsPair('isMicrophoneOn', false));
    await phone.say('mute', false);
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('a phone call takes the microphone, also from the next call', (
    tester,
  ) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await phone.say('microphoneTaken', true);
    expect(stage.call.sound.now.value.state, CaptureState.taken);
    expect(stage.said.last, const VoiceSignalMic(state: .off));
    await stage.joinAndConnect();
    expect(stage.call.sound.now.value.state, CaptureState.taken);
    expect(stage.webRtc.sent, isEmpty);
    await phone.say('microphoneTaken', false);
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('the reader chooses where the sound comes out', (tester) async {
    final phone = _PlayedPhone(tester);
    final stage = await CallStage.start(tester);
    await phone.say('devices', [
      {'route': 'speaker', 'name': '', 'isUsed': true},
      {'route': 'bluetooth', 'name': 'Buds', 'isUsed': false},
    ]);
    final CallPhone(:devices, :playThrough) = stage.calls.phone;
    expect(devices.value.map((it) => (it.route, it.name, it.isUsed)), [
      (SoundRoute.speaker, '', true),
      (SoundRoute.bluetooth, 'Buds', false),
    ]);
    playThrough(.bluetooth);
    expect(phone.heard.last.arguments, 'bluetooth');
  });
}
