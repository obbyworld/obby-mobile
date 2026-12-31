import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';

import 'call_stage.dart';

void main() {
  testWidgets('a call sends the microphone and nothing else', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.sent, {'microphone'});
    expect(stage.said.last, isA<VoiceSignalMic>());
  });

  testWidgets('nothing is captured before the call is connected', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.join();
    expect(stage.phase, isA<CallJoining>());
    expect(stage.webRtc.started, isEmpty);
  });

  testWidgets('with a relay we connect only through it', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.join();
    expect(stage.webRtc.connections.single, {
      'iceTransportPolicy': 'relay',
      'iceServers': [
        {
          'urls': [callRelay],
          'username': 'maya',
          'credential': 'pass',
        },
      ],
    });
  });

  testWidgets('without a relay we ask before the server sees our network', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, hasRelay: false);
    await stage.join();
    expect(
      stage.phase,
      isA<CallNeedsConsent>().having((it) => it.isDirect, 'direct', isTrue),
    );
    expect(stage.webRtc.connections, isEmpty);
    await stage.consent();
    expect(stage.webRtc.connections.single, {
      'iceTransportPolicy': 'all',
      'iceServers': <Object>[],
    });
    stage.calls.leave();
    await stage.joinAndConnect();
    expect(stage.phase, isA<CallRunning>());
  });

  testWidgets('a relay of someone else needs the consent of the reader once', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, relay: 'turn:192.0.2.7');
    await stage.join();
    expect(
      stage.phase,
      isA<CallNeedsConsent>().having((it) => it.relays, 'relays', {
        '192.0.2.7',
      }),
    );
    // The reader may take as long as they want.
    await tester.pump(const Duration(minutes: 5));
    expect(stage.webRtc.connections, isEmpty);
    await stage.consent();
    expect(stage.webRtc.connections, hasLength(1));
    stage.calls.leave();
    await stage.joinAndConnect();
    expect(stage.phase, isA<CallRunning>());
  });

  testWidgets('a muted reader sends nothing and records nothing', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.sound.wish = null;
    await stage.settle();
    expect(stage.webRtc.sent, isEmpty);
    expect(stage.webRtc.captured, isEmpty);
    expect(stage.call.sound.now.value.state, CaptureState.off);
    expect((stage.said.last as VoiceSignalMic).state, OnOff.off);
  });

  testWidgets('WebRTC records only while the reader wants the microphone', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    final question = stage.webRtc.question = Completer();
    await stage.joinAndConnect();
    expect(stage.webRtc.records, isFalse);
    question.complete();
    await stage.settle();
    expect(stage.webRtc.records, isTrue);
    final sound = stage.call.sound..wish = null;
    await stage.settle();
    expect(stage.webRtc.records, isFalse);
    sound.wish = .microphone;
    await stage.settle();
    expect(stage.webRtc.records, isTrue);

    sound.wish = null;
    await stage.hearEnd(const CallEndRemoved());
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.records, isFalse);
  });

  testWidgets('WebRTC never records for someone who only watches', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, role: .viewer);
    await stage.joinAndConnect();
    expect(stage.webRtc.records, isFalse);
  });

  testWidgets('the phone prepares the microphone each time the reader turns it '
      'on, once they allowed it', (tester) async {
    final stage = await CallStage.start(tester);
    int preparations() =>
        stage.toldPhone.where((it) => it.method == 'prepareMicrophone').length;
    final question = stage.webRtc.question = Completer();
    await stage.joinAndConnect();
    expect(preparations(), 0);
    question.complete();
    await stage.settle();
    expect(preparations(), 1);
    final sound = stage.call.sound..wish = null;
    await stage.settle();
    sound.wish = .microphone;
    await stage.settle();
    expect(preparations(), 2);
  });

  testWidgets('a microphone that gives no sound is not on', (tester) async {
    final stage = await CallStage.start(tester);
    stage.webRtc.hasSound = false;
    await stage.joinAndConnect();
    final sound = stage.call.sound;
    await tester.pump(const Duration(seconds: 4));
    expect(sound.now.value.state, CaptureState.on);
    await tester.pump(const Duration(seconds: 2));
    expect(sound.now.value.state, CaptureState.failed);
    await stage.settle();
    expect(stage.webRtc.captured, isEmpty);
    expect(stage.webRtc.records, isFalse);
    expect(stage.said.last, const VoiceSignalMic(state: .off));

    stage.webRtc.hasSound = true;
    sound.wish = .microphone;
    await stage.settle();
    await tester.pump(const Duration(seconds: 6));
    expect(sound.now.value.state, CaptureState.on);
    stage.webRtc.hasSound = false;
    await tester.pump(const Duration(seconds: 6));
    expect(sound.now.value.state, CaptureState.failed);
  });

  testWidgets('a microphone without sound after a loss is not on either', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndRemoved());
    stage.webRtc.hasSound = false;
    await stage.connect();
    expect(stage.call.sound.now.value.state, CaptureState.on);
    await tester.pump(const Duration(seconds: 6));
    expect(stage.call.sound.now.value.state, CaptureState.failed);
  });

  testWidgets('a microphone that is taken may be without sound', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final sound = stage.call.sound..isTaken = true;
    stage.webRtc.hasSound = false;
    await tester.pump(const Duration(seconds: 20));
    expect(sound.now.value.state, CaptureState.taken);
    sound.isTaken = false;
    await tester.pump(const Duration(seconds: 4));
    stage.webRtc.hasSound = true;
    await tester.pump(const Duration(seconds: 6));
    expect(sound.now.value.state, CaptureState.on);
  });

  testWidgets(
    'nothing is sent while the microphone is taken, and it comes back',
    (tester) async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      final sound = stage.call.sound..isTaken = true;
      expect(sound.now.value.state, CaptureState.taken);
      await stage.settle();
      expect(stage.webRtc.sent, isEmpty);
      expect(stage.said.last, const VoiceSignalMic(state: .off));
      await tester.pump(const Duration(seconds: 29));
      sound.isTaken = false;
      await stage.settle();
      expect(sound.now.value.state, CaptureState.on);
      expect(stage.webRtc.sent, {'microphone'});
      expect(stage.said.last, const VoiceSignalMic(state: .on));
    },
  );

  testWidgets('a microphone that was taken for long stays off', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final sound = stage.call.sound..isTaken = true;
    await tester.pump(const Duration(seconds: 31));
    sound.isTaken = false;
    await stage.settle();
    expect(sound.now.value.state, CaptureState.failed);
    expect(stage.webRtc.captured, isEmpty);
    sound.wish = .microphone;
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('a microphone that was taken while the phone slept stays off', (
    tester,
  ) async {
    var now = DateTime.utc(2027);
    await withClock(Clock(() => now), () async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      stage.call.sound.isTaken = true;
      now = now.add(const Duration(minutes: 10));
      stage.call.sound.isTaken = false;
      await stage.settle();
      expect(stage.call.sound.now.value.state, CaptureState.failed);
      expect(stage.call.sound.wish, isNull);
      expect(stage.webRtc.captured, isEmpty);
    });
  });

  testWidgets('a microphone turned on while it is taken sends nothing yet', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final sound = stage.call.sound
      ..wish = null
      ..isTaken = true
      ..wish = .microphone;
    await stage.settle();
    expect(sound.now.value.state, CaptureState.taken);
    expect(stage.webRtc.sent, isEmpty);
  });

  testWidgets('a camera that gives no more pictures counts as off', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final picture = stage.call.picture..wish = .camera;
    await stage.settle();
    Future<void> wait({required int pictures}) async {
      for (var second = 0; second < 3; second++) {
        stage.webRtc.pictureCount += pictures;
        await tester.pump(const Duration(seconds: 1));
        await stage.settle();
      }
    }

    await wait(pictures: 0);
    expect(picture.now.value.state, CaptureState.on);
    await wait(pictures: 30);
    expect(picture.now.value.state, CaptureState.on);
    await wait(pictures: 0);
    expect(picture.now.value.state, CaptureState.taken);
    expect(stage.webRtc.sent, {'microphone'});
    expect(stage.said, contains(const VoiceSignalVideo(state: .off)));
    await wait(pictures: 30);
    expect(picture.now.value.state, CaptureState.on);
    expect(stage.webRtc.sent, {'microphone', 'camera'});
    expect(stage.returnSounds, 1);
    stage.calls.leave();
  });

  testWidgets('a camera that never gives a picture is not on', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final picture = stage.call.picture;
    Future<void> wait({required int seconds}) async {
      for (var second = 0; second < seconds; second++) {
        await tester.pump(const Duration(seconds: 1));
        await stage.settle();
      }
    }

    Future<void> expectNoPicture() async {
      expect(picture.wish, CaptureSource.camera);
      await wait(seconds: 5);
      expect(picture.now.value.state, CaptureState.failed);
      expect(picture.wish, isNull);
      expect(stage.webRtc.sent, {'microphone'});
      expect(stage.said.last, const VoiceSignalVideo(state: .off));
      expect(stage.shownByPhone, containsPair('status', null));
    }

    picture.wish = .camera;
    await stage.settle();
    await expectNoPicture();

    for (final comeBack in [
      () async {
        await stage.hearEnd(const CallEndRemoved());
        stage.webRtc.pictureCount = 0;
        await stage.connect();
      },
      () async {
        await stage.sendToBackground();
        await stage.bringBack();
      },
    ]) {
      picture.wish = .camera;
      await stage.settle();
      stage.webRtc.pictureCount += 30;
      await wait(seconds: 1);
      expect(picture.now.value.state, CaptureState.on);
      await comeBack();
      await expectNoPicture();
    }
  });

  testWidgets('Android opens a camera that was taken only once the reader is '
      'back in the app', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final picture = stage.call.picture..wish = .camera;
    await stage.settle();
    Future<void> wait() async {
      await tester.pump(const Duration(seconds: 1));
      await stage.settle();
    }

    stage.webRtc.pictureCount = 30;
    await wait();
    await wait();
    expect(picture.now.value.state, CaptureState.taken);
    const <AppLifecycleState>[
      .inactive,
      .resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await stage.settle();
    expect(stage.webRtc.started, ['microphone', 'camera', 'camera']);
    expect(stage.webRtc.captured, hasLength(2));
    expect(stage.webRtc.sent, {'microphone', 'camera'});
    expect(stage.returnSounds, 1);
    stage.calls.leave();
  });

  testWidgets('nothing films while the app is out of sight', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final picture = stage.call.picture..wish = .camera;
    await stage.settle();
    await stage.sendToBackground();
    expect(stage.webRtc.captured.values, {'microphone'});
    expect(stage.webRtc.sent, {'microphone'});
    expect(stage.said.last, const VoiceSignalVideo(state: .off));
    expect(picture.now.value.state, CaptureState.away);
    expect(picture.wish, CaptureSource.camera);

    await stage.hearEnd(const CallEndRemoved());
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.captured.values, {'microphone'});

    await tester.pump(const Duration(seconds: 20));
    final sounds = stage.returnSounds;
    await stage.bringBack();
    expect(stage.webRtc.sent, {'microphone', 'camera'});
    expect(stage.said.last, const VoiceSignalVideo(state: .on));
    expect(stage.returnSounds, sounds + 1);
    stage.calls.leave();
  });

  testWidgets('who is back after long is filmed only after a tap', (
    tester,
  ) async {
    var now = DateTime.utc(2027);
    await withClock(Clock(() => now), () async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      final picture = stage.call.picture..wish = .camera;
      await stage.settle();
      await stage.sendToBackground();
      now = now.add(const Duration(seconds: 20));
      await stage.hearEnd(const CallEndRemoved());
      await stage.connect();
      now = now.add(const Duration(seconds: 20));
      await stage.bringBack();
      expect(stage.phase, isA<CallRunning>());
      expect(picture.now.value.state, CaptureState.failed);
      expect(picture.wish, isNull);
      expect(stage.webRtc.sent, {'microphone'});
      expect(stage.webRtc.started.where((it) => it == 'camera'), hasLength(1));

      picture.wish = .camera;
      await stage.settle();
      expect(stage.webRtc.sent, {'microphone', 'camera'});
      stage.calls.leave();
    });
  });

  testWidgets('a camera that was taken while the phone slept stays off', (
    tester,
  ) async {
    var now = DateTime.utc(2027);
    await withClock(Clock(() => now), () async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      final picture = stage.call.picture..wish = .camera;
      await stage.settle();
      picture.isTaken = true;
      now = now.add(const Duration(minutes: 10));
      const <AppLifecycleState>[
        .inactive,
        .resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await stage.settle();
      expect(picture.now.value.state, CaptureState.failed);
      expect(stage.webRtc.captured.values, {'microphone'});
      stage.calls.leave();
    });
  });

  testWidgets('the camera films on in a small window', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await stage.settle();
    tester.binding.handleAppLifecycleStateChanged(.inactive);
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone', 'camera'});
    tester.binding.handleAppLifecycleStateChanged(.resumed);
    await stage.settle();
    expect(stage.webRtc.started, ['microphone', 'camera']);
    stage.calls.leave();
  });

  testWidgets('the camera comes back in a small window too', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await stage.settle();
    await stage.sendToBackground();
    final answer = stage.cameraIsFree = Completer();
    await stage.hearLifecycle(const [.hidden, .inactive]);
    // The reader opens the app while we still wait for the camera.
    await stage.hearLifecycle(const [.resumed]);
    expect(
      stage.toldPhone.where((it) => it.method == 'awaitCamera'),
      hasLength(1),
    );
    answer.complete(true);
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone', 'camera'});

    await stage.sendToBackground();
    expect(stage.webRtc.sent, {'microphone'});
    await stage.hearLifecycle(const [.hidden, .inactive]);
    expect(stage.webRtc.sent, {'microphone', 'camera'});
    stage.calls.leave();
  });

  testWidgets('the screen is shared on while the app is out of sight', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .screen;
    await stage.settle();
    await stage.sendToBackground();
    await stage.bringBack();
    expect(stage.webRtc.sent, {'microphone', 'screen'});
    expect(stage.webRtc.started, ['microphone', 'screen']);
  });

  for (final isFree in [true, false]) {
    testWidgets('the camera comes back only once it is free: $isFree', (
      tester,
    ) async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      final picture = stage.call.picture..wish = .camera;
      await stage.settle();
      await stage.sendToBackground();
      final answer = stage.cameraIsFree = Completer();
      await stage.bringBack();
      expect(picture.now.value.state, CaptureState.away);
      answer.complete(isFree);
      await stage.settle();
      expect(
        picture.now.value.state,
        isFree ? CaptureState.on : CaptureState.failed,
      );
      stage.cameraIsFree = null;
      picture.wish = null;
      await stage.settle();
      picture.wish = .camera;
      await stage.settle();
      expect(stage.webRtc.sent, {'microphone', 'camera'});
      stage.calls.leave();
    });
  }

  testWidgets('the camera stays off when the reader leaves again before it is '
      'free', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await stage.settle();
    await stage.sendToBackground();
    final answer = stage.cameraIsFree = Completer();
    await stage.bringBack();
    await stage.sendToBackground();
    answer.complete(true);
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
    await stage.bringBack();
    expect(stage.webRtc.sent, {'microphone', 'camera'});
    stage.calls.leave();
  });

  testWidgets('muting while the phone still asks for the microphone counts', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    final question = stage.webRtc.question = Completer();
    await stage.joinAndConnect();
    expect(stage.call.sound.now.value.state, CaptureState.starting);
    stage.call.sound.wish = null;
    question.complete();
    await stage.settle();
    expect(stage.webRtc.captured, isEmpty);
    expect(stage.call.sound.now.value.state, CaptureState.off);
  });

  testWidgets('without the permission the reader is in the call and listens', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    stage.webRtc.refusal = 'NotAllowedError';
    await stage.joinAndConnect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.call.sound.now.value.state, CaptureState.denied);
    expect((stage.said.last as VoiceSignalMic).state, OnOff.off);
  });

  testWidgets('the screen takes the place of the camera', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone', 'camera'});
    stage.call.picture.wish = .screen;
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone', 'screen'});
    expect(stage.webRtc.captured.values, isNot(contains('camera')));
  });

  for (final reason in const [
    CallEndParted(),
    CallEndKicked(by: 'ada', reason: 'enough'),
    CallEndQuit(),
    CallEndChannelRenamed(to: '^other'),
    CallEndTakenOver(),
    CallEndRefused(error: 'room_full'),
  ]) {
    testWidgets('${reason.runtimeType} stops everything for good', (
      tester,
    ) async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      stage.call.picture.wish = .camera;
      await stage.settle();
      await stage.hearEnd(reason);
      expect((stage.phase as CallOver).reason, reason);
      expect(stage.webRtc.captured, isEmpty);
      expect(stage.webRtc.closed, hasLength(1));
      await stage.hearThatWeAreInTheChannel();
      await tester.pump(const Duration(minutes: 1));
      expect(stage.joins, hasLength(1));
      expect(stage.webRtc.started, ['microphone', 'camera']);
    });
  }

  final ways = <String, void Function(CallStage stage)>{
    'another login': (stage) =>
        stage.session.logIn(account: 'iris', password: 'pass'),
    'a provider': (stage) => stage.session.signIn((
      secret: const Secret('t0ken'),
      issuer: 'https://login.example.org',
      clientId: 'obby',
      scopes: '',
      provider: '',
    )),
    'a guest': (stage) => stage.session.goOnAsGuest(),
    'recovery': (stage) => stage.session.recover(),
    'another address': (stage) {
      stage.phone.values.of(Setting.host, server: 'one').value =
          'other.example.org';
      stage.session.useSettings();
    },
    'an account of our own': (stage) {
      stage.phone.values.of(Setting.account, server: 'one').value = 'maya';
      stage.session.connect();
    },
    'turning the server off': (stage) => stage.session.disconnect(),
    'removing the server': (stage) => unawaited(stage.session.close()),
  };
  for (final MapEntry(key: name, value: goAway) in ways.entries) {
    for (final isLost in [false, true]) {
      testWidgets('$name ends a call for good, lost before: $isLost', (
        tester,
      ) async {
        final stage = await CallStage.start(tester);
        await stage.joinAndConnect();
        final call = stage.call..picture.wish = .camera;
        await stage.settle();
        if (isLost) await stage.hearEnd(const CallEndDisconnected());
        await tester.runAsync(() async => goAway(stage));
        await stage.settle();
        expect(call.phase.value, isA<CallOver>());
        expect(stage.webRtc.captured, isEmpty);
        expect(stage.webRtc.closed, {'connection1'});
        await stage.hearThatWeAreInTheChannel();
        await tester.pump(const Duration(minutes: 5));
        expect(stage.joins, hasLength(1));
      });
    }
  }

  testWidgets('a call comes back by itself after a short loss, as it was', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    stage.call.sound.wish = null;
    await stage.settle();
    await stage.hearEnd(const CallEndDisconnected());
    expect(stage.phase, isA<CallReturning>());
    expect(stage.webRtc.captured, isEmpty);
    await tester.pump(const Duration(seconds: 20));
    expect(stage.joins, hasLength(1), reason: 'the server knows us only later');
    await stage.hearThatWeAreInTheChannel();
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.sent, {'camera'});
    await tester.pump(const Duration(minutes: 1));
    expect(stage.phase, isA<CallRunning>());
    stage.calls.leave();
  });

  testWidgets('a call goes on under a new nick, as it was', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    stage.call.sound.wish = null;
    await stage.settle();
    await stage.hearEnd(const CallEndNickChanged());
    expect(stage.phase, isA<CallReturning>());
    expect(stage.webRtc.captured, isEmpty);
    expect(stage.webRtc.closed, hasLength(1));
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.sent, {'camera'});
    expect(stage.joins, hasLength(2));
    expect(stage.returnSounds, 1);
    stage.calls.leave();
  });

  testWidgets('a new nick while the call comes back does not end it', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndDisconnected());
    await stage.hearThatWeAreInTheChannel();
    await stage.hearEnd(const CallEndNickChanged());
    expect(stage.phase, isA<CallReturning>());
    await tester.pump(const Duration(seconds: 2));
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('a new nick does not keep a lost call for longer', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndDisconnected());
    await tester.pump(const Duration(seconds: 28));
    await stage.hearThatWeAreInTheChannel();
    await stage.hearEnd(const CallEndNickChanged());
    await tester.pump(const Duration(seconds: 3));
    expect((stage.phase as CallOver).reason, const CallEndDisconnected());
    expect(stage.webRtc.captured, isEmpty);
    await stage.settle();
  });

  testWidgets('a sound says that the others hear us again', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    expect(stage.returnSounds, 0, reason: 'the reader has just joined');
    await stage.hearEnd(const CallEndDisconnected());
    await stage.hearThatWeAreInTheChannel();
    expect(stage.returnSounds, 0);
    await stage.connect();
    expect(stage.webRtc.sent, {'microphone'});
    expect(stage.returnSounds, 1);
  });

  testWidgets('no sound says so before the microphone is on', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndRemoved());
    final question = stage.webRtc.question = Completer();
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.returnSounds, 0);
    question.complete();
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
    expect(stage.returnSounds, 1);
  });

  testWidgets('the end of a call that we left leaves the next one alone', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndLeft());
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('who comes back muted hears no sound, also when they unmute', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.sound.wish = null;
    await stage.hearEnd(const CallEndDisconnected());
    await stage.hearThatWeAreInTheChannel();
    await stage.connect();
    stage.call.sound.wish = .microphone;
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
    expect(stage.returnSounds, 0);
  });

  for (final (name, fallAsleep) in [
    ('while it runs', (CallStage stage) async {}),
    (
      'while it comes back',
      (CallStage stage) async {
        await stage.hearEnd(const CallEndDisconnected());
        await stage.hearThatWeAreInTheChannel();
      },
    ),
  ]) {
    testWidgets('a phone that sleeps $name ends the call', (tester) async {
      var now = DateTime.utc(2027);
      await withClock(Clock(() => now), () async {
        final stage = await CallStage.start(tester);
        await stage.joinAndConnect();
        await fallAsleep(stage);
        now = now.add(const Duration(hours: 1));
        await stage.connect();
        await tester.pump(const Duration(seconds: 5));
        expect((stage.phase as CallOver).reason, isA<CallEndDisconnected>());
        expect(stage.webRtc.captured, isEmpty);
        expect(stage.returnSounds, 0);
      });
    });
  }

  testWidgets('a loss counts from when the call last ran', (tester) async {
    var now = DateTime.utc(2027);
    await withClock(Clock(() => now), () async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      now = now.add(const Duration(hours: 1));
      stage.webRtc.change('disconnected');
      await stage.settle();
      expect((stage.phase as CallOver).reason, isA<CallEndDisconnected>());
      expect(stage.joins, hasLength(1));
    });
  });

  testWidgets('a server whose answers we refuse is asked ever more rarely', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    stage.webRtc.isStubborn = true;
    await stage.join();
    for (var second = 0; second < 32; second++) {
      await tester.pump(const Duration(seconds: 1));
      await stage.settle();
    }
    expect((stage.phase as CallOver).reason, isA<CallEndUnanswered>());
    expect(stage.joins, hasLength(lessThan(8)));
  });

  testWidgets('a server that throws us out again and again too', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    for (var second = 0; second < 120; second++) {
      if (stage.phase is CallRunning) {
        await stage.hearEnd(const CallEndRemoved());
      }
      await tester.pump(const Duration(seconds: 1));
      if (stage.phase is CallReturning && stage.webRtc.hasOpenConnection) {
        await stage.connect();
      }
    }
    expect(stage.phase, isA<CallOver>());
    expect(stage.joins, hasLength(lessThan(9)));
    await stage.settle();
  });

  testWidgets('a server that never answers is not called a lost call', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    stage.isAnswering = false;
    await stage.join();
    await tester.pump(const Duration(seconds: 31));
    expect((stage.phase as CallOver).reason, isA<CallEndUnanswered>());
  });

  testWidgets('a channel that does not let us in ends the call', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    stage.channels = [];
    stage.session.send(const CommandJoin(channel: ''));
    await stage.settle();
    await stage.hearThatWeAreInTheChannel();
    await stage.join();
    await stage.hear(
      const ObbyEventModelChanged(
        change: ModelChangeChannelParted(
          channel: callChannel,
          why: PartedRefused(code: 'ERR_BANNEDFROMCHAN', text: ''),
        ),
      ),
    );
    expect((stage.phase as CallOver).reason, isA<CallEndNotInChannel>());
  });

  testWidgets('a server is gone with its call', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await tester.runAsync(stage.session.close);
    await stage.settle();
    expect(stage.calls.current.value, isNull);
  });

  testWidgets('a microphone that is off leaves nothing behind', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    expect(stage.webRtc.held, hasLength(1));
    stage.call.sound.wish = null;
    await stage.settle();
    expect(stage.webRtc.held, isEmpty);
  });

  testWidgets('a relay may be written in capital letters', (tester) async {
    final stage = await CallStage.start(
      tester,
      relay: 'TURN:relay.irc.example.org',
    );
    await stage.join();
    expect(stage.phase, isA<CallJoining>());
    expect(stage.webRtc.connections.single['iceTransportPolicy'], 'relay');
  });

  testWidgets('only who talks and came first may demote others', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    stage.earlier = ['Ada', 'iris'];
    await stage.joinAndConnect();
    await stage.show(kind: .stream, [caller('ada'), caller('maya')]);
    expect(stage.call.mayDemote, isFalse);
    await stage.show(kind: .stream, [
      caller('ada', role: .viewer),
      caller('maya'),
      caller('theo'),
    ]);
    expect(stage.call.mayDemote, isTrue);
    await stage.show(kind: .stream, [caller('ada'), caller('maya')]);
    await stage.hearSignal(
      const VoiceSignalPresence(member: 'ada', state: .left),
    );
    await stage.hearSignal(
      const VoiceSignalPresence(member: 'ada', state: .joined),
    );
    expect(stage.call.mayDemote, isTrue);
  });

  testWidgets('a role counts from when it arrives', (tester) async {
    final stage = await CallStage.start(tester, hasRelay: false, role: .viewer);
    await stage.join();
    expect(stage.phase, isA<CallNeedsConsent>());
    await stage.hearSignal(
      const VoiceSignalRole(member: 'maya', role: .publisher),
    );
    await stage.consent();
    await stage.connect();
    expect(stage.call.isPublisher.value, isTrue);
    expect(stage.webRtc.started, isEmpty);
  });

  testWidgets('a call does not come back by itself after a long loss', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndDisconnected());
    await tester.pump(const Duration(seconds: 31));
    expect((stage.phase as CallOver).reason, isA<CallEndDisconnected>());
    await stage.hearThatWeAreInTheChannel();
    expect(stage.webRtc.started, ['microphone']);
    stage.calls.rejoin();
    await stage.settle();
    await stage.connect();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('when only the media server is lost we join again', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.webRtc.change('disconnected');
    await stage.settle();
    expect(stage.phase, isA<CallReturning>());
    expect(stage.webRtc.captured, isEmpty);
    await tester.pump(const Duration(seconds: 13));
    await tester.pump(const Duration(seconds: 1));
    expect(stage.joins, hasLength(3), reason: 'the network may be back later');
    await stage.connect();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('the screen is not shared again after a loss', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .screen;
    await stage.settle();
    await stage.hearEnd(const CallEndRemoved());
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('an offer of the server starts nothing outside of a call', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.hearSignal(const VoiceSignalOffer(sdp: ''));
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndDisconnected());
    await tester.pump(const Duration(seconds: 31));
    final before = stage.webRtc.called.length;
    await stage.hearSignal(const VoiceSignalOffer(sdp: ''));
    expect(stage.webRtc.called, hasLength(before));
  });

  testWidgets('someone who only watches has no microphone until they want it', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, role: .viewer);
    await stage.joinAndConnect();
    expect(stage.webRtc.started, isEmpty);
    await stage.hearSignal(
      const VoiceSignalRole(member: 'Maya', role: .publisher),
    );
    expect(stage.call.isPublisher.value, isTrue);
    expect(stage.webRtc.started, isEmpty);
    stage.call.sound.wish = .microphone;
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
    await stage.hearSignal(
      const VoiceSignalRole(member: 'maya', role: .viewer),
    );
    expect(stage.webRtc.captured, isEmpty);
  });

  testWidgets('our offer gives way to an offer of the server', (tester) async {
    final stage = await CallStage.start(tester)
      ..isAnswering = false;
    await stage.join();
    await stage.hearSignal(
      const VoiceSignalJoined(
        members: ['ada'],
        role: .publisher,
        turn: TurnCredentials(urls: [callRelay], username: '', password: ''),
      ),
    );
    await stage.hearSignal(const VoiceSignalOffer(sdp: ''));
    expect(stage.webRtc.descriptions, [
      'setRemoteDescription offer',
      'setLocalDescription answer',
    ]);
    // The server answers with the role it has here, so ours has to fit.
    final answer = stage.said.whereType<VoiceSignalAnswer>().single;
    expect(answer.sdp, contains('a=setup:passive'));
  });

  testWidgets('we name no header extension that others use for another', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.join();
    final offer = stage.said.whereType<VoiceSignalOffer>().single;
    expect(offer.sdp, contains('transport-wide-cc'));
    expect(offer.sdp, isNot(contains('sdes:mid')));
  });

  testWidgets('the others see when we speak', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.webRtc.loudness = 0.3;
    await tester.pump(const Duration(seconds: 1));
    expect(stage.said.whereType<VoiceSignalSpeaking>(), hasLength(1));
    stage.webRtc.loudness = 0;
    await tester.pump(const Duration(seconds: 1));
    expect(stage.said.whereType<VoiceSignalSilent>(), isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(stage.said.whereType<VoiceSignalSilent>(), hasLength(1));
  });

  testWidgets('joining again after a kick also joins the channel', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndKicked());
    stage.channels = [];
    await stage.hear(
      const ObbyEventModelChanged(
        change: ModelChangeChannelParted(
          channel: callChannel,
          why: PartedKicked(by: 'ada'),
        ),
      ),
    );
    stage.calls.rejoin();
    await stage.settle();
    expect(stage.joins, hasLength(1));
    expect(stage.joinedChannels, [callChannel]);
    await stage.hearThatWeAreInTheChannel();
    await stage.connect();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('a second call ends the first one', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final first = stage.call;
    stage.calls.join(stage.session, '^other');
    await stage.settle();
    expect(first.phase.value, isA<CallOver>());
    expect(stage.webRtc.closed, contains('connection1'));
    expect(stage.webRtc.captured, isEmpty);
  });
}
