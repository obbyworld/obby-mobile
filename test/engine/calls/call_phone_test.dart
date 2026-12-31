import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';

import 'call_stage.dart';

void main() {
  testWidgets('the phone knows of the call from the tap until its end', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    expect(stage.toldPhone, isEmpty);
    stage.calls.join(stage.session, callChannel);
    expect(stage.toldPhone.last.method, 'show');
    await stage.settle();
    await stage.hearEnd(const CallEndKicked(by: 'ops'));
    expect(stage.toldPhone.last.method, 'hide');
  });

  testWidgets('the phone never learns where the call is', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    expect(stage.shownByPhone.keys, {
      'title',
      'leave',
      'status',
      'isMicrophoneOn',
      'isCameraOn',
      'sharesScreen',
      'mayAsk',
    });
    expect('${stage.toldPhone}', isNot(contains('talk')));
  });

  testWidgets('nothing runs on the phone while we ask the reader', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, hasRelay: false);
    await stage.join();
    expect(stage.toldPhone.last.method, 'hide');
    await stage.consent();
    expect(stage.toldPhone.last.method, 'show');
  });

  testWidgets('the phone asks for its notifications once the reader joined and '
      'answered about the microphone', (tester) async {
    final stage = await CallStage.start(tester, hasRelay: false);
    final question = stage.webRtc.question = Completer();
    await stage.join();
    await stage.consent();
    await stage.connect();
    expect(
      stage.toldPhone
          .where((it) => it.method == 'show')
          .map((it) => (it.arguments as Map<Object?, Object?>)['mayAsk']),
      everyElement(isFalse),
    );
    question.complete();
    await stage.settle();
    expect(stage.shownByPhone, containsPair('mayAsk', true));
  });

  testWidgets('the phone asks a reader without a microphone too', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, role: .viewer);
    await stage.joinAndConnect();
    expect(stage.shownByPhone, containsPair('mayAsk', true));
  });

  testWidgets('the phone keeps the call while it comes back', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await stage.settle();
    stage.toldPhone.clear();
    await stage.hearEnd(const CallEndDisconnected());
    await stage.hearThatWeAreInTheChannel();
    await stage.connect();
    expect(stage.toldPhone.map((it) => it.method).toSet(), {
      'show',
      'prepareMicrophone',
      'playReturn',
    });
    for (final MethodCall(:arguments) in stage.toldPhone.where(
      (it) => it.method == 'show',
    )) {
      expect(arguments, containsPair('isCameraOn', true));
    }
    stage.calls.leave();
  });

  testWidgets('the phone hears of the screen after the reader agreed, and '
      'before we capture it', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    Iterable<String> told() => stage.toldPhone.map((it) => it.method);
    stage.webRtc.maySeeScreen = false;
    stage.call.picture.wish = .screen;
    await stage.settle();
    expect(told(), isNot(contains('announceScreen')));
    expect(stage.call.picture.wish, isNull);
    expect(stage.webRtc.started, isNot(contains('screen')));

    final question = stage.webRtc.question = Completer();
    stage.webRtc.maySeeScreen = true;
    stage.call.picture.wish = .screen;
    await stage.settle();
    expect(told(), contains('announceScreen'));
    expect(told(), isNot(contains('watchScreen')));
    question.complete();
    await stage.settle();
    expect(told(), contains('watchScreen'));
    expect(stage.webRtc.sent, contains('screen'));
  });

  testWidgets('a reader who agrees to share the screen after the call shares '
      'nothing', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final question = stage.webRtc.screenQuestion = Completer();
    stage.call.picture.wish = .screen;
    await stage.settle();
    stage.calls.leave();
    question.complete();
    await stage.settle();
    expect(stage.webRtc.started, isNot(contains('screen')));
    expect(stage.toldPhone.last.method, 'hide');
  });

  testWidgets('a screen whose end the phone cannot watch is not shared', (
    tester,
  ) async {
    final stage = await CallStage.start(tester)
      ..phoneFailsAt = 'watchScreen';
    await stage.joinAndConnect();
    stage.call.picture.wish = .screen;
    await stage.settle();
    expect(stage.webRtc.captured.values, {'microphone'});
    expect(stage.webRtc.held, hasLength(1));
    expect(stage.call.picture.now.value.state, CaptureState.failed);
    expect(stage.shownByPhone, containsPair('sharesScreen', false));
  });

  testWidgets('ending the screen outside of the app turns it off', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final picture = stage.call.picture..wish = .screen;
    await stage.settle();
    await stage.hearPhone('screenStopped');
    await stage.settle();
    expect(picture.wish, isNull);
    expect(stage.webRtc.captured.values, {'microphone'});
    expect(stage.said.last, const VoiceSignalScreen(state: .off));

    picture.wish = .camera;
    await stage.hearPhone('screenStopped');
    await stage.settle();
    expect(stage.webRtc.sent, contains('camera'));
    stage.calls.leave();
  });

  testWidgets('the phone says what the others see', (tester) async {
    final stage = await CallStage.start(tester);
    stage.calls.phone.words = (
      title: 'Voice call',
      leave: 'Leave call',
      camera: 'Camera is on',
      screen: 'You are sharing your screen',
    );
    await stage.joinAndConnect();
    expect(stage.shownByPhone, containsPair('status', null));
    stage.call.picture.wish = .camera;
    await stage.settle();
    expect(stage.shownByPhone, containsPair('status', 'Camera is on'));
    await stage.sendToBackground();
    expect(stage.shownByPhone, containsPair('status', null));
    await stage.bringBack();
    stage.call.picture.wish = .screen;
    await stage.settle();
    expect(
      stage.shownByPhone,
      containsPair('status', 'You are sharing your screen'),
    );
  });

  testWidgets('leaving from the lock screen leaves', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearPhone('leave');
    await stage.settle();
    expect(stage.calls.current.value, isNull);
    expect(stage.said.last, const VoiceSignalLeave());
    expect(stage.webRtc.captured, isEmpty);
  });

  testWidgets('muting on the lock screen mutes', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearPhone('mute', true);
    await stage.settle();
    expect(stage.webRtc.sent, isEmpty);
    expect(stage.shownByPhone, containsPair('isMicrophoneOn', false));
    await stage.hearPhone('mute', false);
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('a phone call takes the microphone, also from the next call', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearPhone('microphoneTaken', true);
    expect(stage.call.sound.now.value.state, CaptureState.taken);
    expect(stage.said.last, const VoiceSignalMic(state: .off));
    await stage.joinAndConnect();
    expect(stage.call.sound.now.value.state, CaptureState.taken);
    expect(stage.webRtc.sent, isEmpty);
    await stage.hearPhone('microphoneTaken', false);
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('the reader chooses where the sound comes out', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.hearPhone('devices', [
      {'route': 'speaker', 'name': '', 'isUsed': true},
      {'route': 'bluetooth', 'name': 'Buds', 'isUsed': false},
    ]);
    final CallPhone(:devices, :playThrough) = stage.calls.phone;
    expect(devices.value.map((it) => (it.route, it.name, it.isUsed)), [
      (SoundRoute.speaker, '', true),
      (SoundRoute.bluetooth, 'Buds', false),
    ]);
    playThrough(.bluetooth);
    expect(stage.toldPhone.last.arguments, 'bluetooth');
  });
}
