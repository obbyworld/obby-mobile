import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';
import 'package:obby_mobile/engine/session.dart';

import '../connected_session.dart';
import '../engine_fixture.dart';
import 'played_webrtc.dart';

const _channel = '^talk';
const _relay = 'turn:relay.irc.example.org:3478';

/// A call with a media server that does what the engine and the real one do.
final class _Stage {
  new _(this._tester, this.webRtc);

  static Future<_Stage> start(
    WidgetTester tester, {
    String relay = _relay,
    bool hasRelay = true,
    VoiceRole role = .publisher,
  }) async {
    final stage = _Stage._(tester, PlayedWebRtc())
      .._role = role
      .._turn = hasRelay
          ? TurnCredentials(urls: [relay], username: 'maya', password: 'pass')
          : null;
    final (phone, session) = (await tester.runAsync(() async {
      final made = await connectedSession(tester, onSend: stage._onSend);
      made.$1.values.of(Setting.host, server: 'one').value = 'irc.example.org';
      return made;
    }))!;
    stage
      ..phone = phone
      ..session = session
      ..calls = Calls(phone.values);
    addTearDown(stage.calls.leave);
    return stage;
  }

  final WidgetTester _tester;
  final PlayedWebRtc webRtc;
  late final Phone phone;
  late final Session session;
  late final Calls calls;
  late final VoiceRole _role;
  late final TurnCredentials? _turn;
  final List<VoiceSignal> said = [];
  List<ObbyEvent> _news = [];

  /// Whether the server lets us in when we ask.
  bool isAnswering = true;

  Call get call => calls.current.value!;
  CallPhase get phase => call.phase.value;
  Iterable<VoiceSignalJoin> get joins => said.whereType();

  List<ObbyEvent> _onSend(Command command) {
    if (command case CommandSendVoiceSignal(:final signal)) {
      said.add(signal);
      return [
        for (final answer in switch (signal) {
          VoiceSignalJoin() when isAnswering => [
            VoiceSignalJoined(members: const [], role: _role, turn: _turn),
          ],
          VoiceSignalOffer() => [const VoiceSignalAnswer(sdp: '')],
          _ => const <VoiceSignal>[],
        })
          ObbyEventVoice(channel: _channel, signal: answer),
        if (signal is VoiceSignalJoin && isAnswering)
          const ObbyEventCallOfferNeeded(channel: _channel),
      ];
    }
    final news = _news;
    _news = [];
    return news;
  }

  Future<void> hear(ObbyEvent event) async {
    _news = [event];
    await _tester.runAsync(
      () async => session.send(const CommandRequestCallOffer(channel: '')),
    );
    await settle();
  }

  Future<void> hearSignal(VoiceSignal signal) =>
      hear(ObbyEventVoice(channel: _channel, signal: signal));

  Future<void> hearEnd(CallEnd reason) =>
      hear(ObbyEventCallEnded(channel: _channel, reason: reason));

  Future<void> hearThatWeAreInTheChannel() => hear(
    const ObbyEventModelChanged(
      change: ModelChangeChannelJoined(channel: _channel),
    ),
  );

  /// The session lives on the real clock, and the call on that of the test.
  Future<void> settle() async {
    for (var i = 0; i < 3; i++) {
      await _tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await _tester.pump(const Duration(milliseconds: 1));
    }
  }

  /// The answer is written to a file, which takes the real clock.
  Future<void> consent() async {
    await _tester.runAsync(() async => call.consent());
    await settle();
  }

  Future<void> join() async {
    calls.join(session, _channel);
    await settle();
  }

  Future<void> connect() async {
    webRtc.change('connected');
    await settle();
  }

  Future<void> joinAndConnect() async {
    await join();
    await connect();
  }
}

void main() {
  testWidgets('a call sends the microphone and nothing else', (tester) async {
    final stage = await _Stage.start(tester);
    await stage.joinAndConnect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.webRtc.sent, {'microphone'});
    expect(stage.said.last, isA<VoiceSignalMic>());
  });

  testWidgets('nothing is captured before the call is connected', (
    tester,
  ) async {
    final stage = await _Stage.start(tester);
    await stage.join();
    expect(stage.phase, isA<CallJoining>());
    expect(stage.webRtc.started, isEmpty);
  });

  testWidgets('with a relay we connect only through it', (tester) async {
    final stage = await _Stage.start(tester);
    await stage.join();
    expect(stage.webRtc.connections.single, {
      'iceTransportPolicy': 'relay',
      'iceServers': [
        {
          'urls': [_relay],
          'username': 'maya',
          'credential': 'pass',
        },
      ],
    });
  });

  testWidgets('without a relay we ask before the server sees our network', (
    tester,
  ) async {
    final stage = await _Stage.start(tester, hasRelay: false);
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
    final stage = await _Stage.start(tester, relay: 'turn:192.0.2.7');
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
    final stage = await _Stage.start(tester);
    await stage.joinAndConnect();
    stage.call.sound.wish = null;
    await stage.settle();
    expect(stage.webRtc.sent, isEmpty);
    expect(stage.webRtc.captured, isEmpty);
    expect(stage.call.sound.now.value.state, CaptureState.off);
    expect((stage.said.last as VoiceSignalMic).state, OnOff.off);
  });

  testWidgets('muting while the phone still asks for the microphone counts', (
    tester,
  ) async {
    final stage = await _Stage.start(tester);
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
    final stage = await _Stage.start(tester);
    stage.webRtc.refusal = 'NotAllowedError';
    await stage.joinAndConnect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.call.sound.now.value.state, CaptureState.denied);
    expect((stage.said.last as VoiceSignalMic).state, OnOff.off);
  });

  testWidgets('the screen takes the place of the camera', (tester) async {
    final stage = await _Stage.start(tester);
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
    CallEndNickChanged(),
    CallEndTakenOver(),
    CallEndRefused(error: 'room_full'),
  ]) {
    testWidgets('${reason.runtimeType} stops everything for good', (
      tester,
    ) async {
      final stage = await _Stage.start(tester);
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

  testWidgets('a call comes back by itself after a short loss, as it was', (
    tester,
  ) async {
    final stage = await _Stage.start(tester);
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
  });

  testWidgets('a call does not come back by itself after a long loss', (
    tester,
  ) async {
    final stage = await _Stage.start(tester);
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
    final stage = await _Stage.start(tester);
    await stage.joinAndConnect();
    stage.webRtc.change('disconnected');
    await stage.settle();
    expect(stage.phase, isA<CallReturning>());
    expect(stage.webRtc.captured, isEmpty);
    await tester.pump(const Duration(seconds: 13));
    expect(stage.joins, hasLength(3), reason: 'the network may be back later');
    await stage.connect();
    expect(stage.webRtc.sent, {'microphone'});
  });

  testWidgets('the screen is not shared again after a loss', (tester) async {
    final stage = await _Stage.start(tester);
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
    final stage = await _Stage.start(tester);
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
    final stage = await _Stage.start(tester, role: .viewer);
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
    final stage = await _Stage.start(tester)
      ..isAnswering = false;
    await stage.join();
    await stage.hearSignal(
      const VoiceSignalJoined(
        members: ['ada'],
        role: .publisher,
        turn: TurnCredentials(urls: [_relay], username: '', password: ''),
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
    final stage = await _Stage.start(tester);
    await stage.join();
    final offer = stage.said.whereType<VoiceSignalOffer>().single;
    expect(offer.sdp, contains('transport-wide-cc'));
    expect(offer.sdp, isNot(contains('sdes:mid')));
  });

  testWidgets('the others see when we speak', (tester) async {
    final stage = await _Stage.start(tester);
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

  testWidgets('a second call ends the first one', (tester) async {
    final stage = await _Stage.start(tester);
    await stage.joinAndConnect();
    final first = stage.call;
    stage.calls.join(stage.session, '^other');
    await stage.settle();
    expect(first.phase.value, isA<CallOver>());
    expect(stage.webRtc.closed, contains('connection1'));
    expect(stage.webRtc.captured, isEmpty);
  });
}
