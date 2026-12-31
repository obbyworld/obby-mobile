import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

import '../../../tool/demo/channels.dart';
import '../connected_session.dart';
import '../engine_fixture.dart';
import 'played_webrtc.dart';

const callChannel = '^talk';
const callRelay = 'turn:relay.irc.example.org:3478';

VoiceParticipant caller(
  String nick, {
  VoiceRole role = .publisher,
  OnOff? mic = .on,
  OnOff? video,
  OnOff? screen,
  OnOff? hand,
  OnOff speaking = .off,
}) => VoiceParticipant(
  nick: nick,
  role: role,
  mic: mic,
  video: video,
  screen: screen,
  hand: hand,
  speaking: speaking,
);

/// A call with a media server that does what the engine and the real one do.
final class CallStage {
  new _(this._tester, this.webRtc);

  static Future<CallStage> start(
    WidgetTester tester, {
    String relay = callRelay,
    bool hasRelay = true,
    VoiceRole role = .publisher,
    Map<String, String> metadata = const {},
  }) async {
    final stage = CallStage._(tester, PlayedWebRtc());
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('world.obby.mobile/call'),
      (call) async {
        stage.toldPhone.add(call);
        if (call.method == stage.phoneFailsAt) {
          throw PlatformException(code: call.method);
        }
        return call.method == 'awaitCamera'
            ? await stage.cameraIsFree?.future
            : null;
      },
    );
    stage
      .._role = role
      .._turn = hasRelay
          ? TurnCredentials(urls: [relay], username: 'maya', password: 'pass')
          : null;
    final (phone, session) = (await tester.runAsync(() async {
      final made = await connectedSession(
        tester,
        caps: const [Capability(name: 'obsidianirc/voice')],
        onSend: stage._onSend,
        onCall: () => stage._room,
        onRead: (call) => switch (call) {
          Read<List<TargetSummary>>() => [
            for (final channel in stage.channels)
              sampleTarget(channel, metadata: metadata),
          ],
          _ => null,
        },
      );
      made.$1.values.of(Setting.host, server: 'one').value = 'irc.example.org';
      return made;
    }))!;
    stage
      ..phone = phone
      ..session = session
      ..calls = Calls(phone.values);
    addTearDown(stage.calls.leave);
    while (session.targets.value.isEmpty) {
      await stage.settle();
    }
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

  /// What the system half of the app was asked to do.
  final List<MethodCall> toldPhone = [];

  /// Holds the answer back whether we may open the camera again.
  Completer<bool>? cameraIsFree;

  /// What it cannot do.
  String? phoneFailsAt;

  Map<Object?, Object?> get shownByPhone =>
      toldPhone.last.arguments as Map<Object?, Object?>;

  /// How often we heard that the others hear us again.
  int get returnSounds =>
      toldPhone.where((it) => it.method == 'playReturn').length;

  Future<void> hearPhone(String method, [Object? arguments]) =>
      _tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'world.obby.mobile/call',
        const StandardMethodCodec().encodeMethodCall(
          MethodCall(method, arguments),
        ),
        null,
      );
  List<ObbyEvent> _news = [];

  /// Where we are.
  List<String> channels = [callChannel, '^other'];
  VoiceRoom? _room;

  /// Who is in the call before we join.
  List<String> earlier = const [];

  /// Whether the server lets us in when we ask.
  bool isAnswering = true;

  Call get call => calls.current.value!;
  CallPhase get phase => call.phase.value;
  Iterable<VoiceSignalJoin> get joins => said.whereType();

  final List<String> joinedChannels = [];

  List<ObbyEvent> _onSend(Command command) {
    if (command case CommandJoin(:final channel)) joinedChannels.add(channel);
    if (command case CommandSendVoiceSignal(:final signal)) {
      said.add(signal);
      return [
        for (final answer in switch (signal) {
          VoiceSignalJoin() when isAnswering => [
            VoiceSignalJoined(members: earlier, role: _role, turn: _turn),
          ],
          VoiceSignalOffer() => [const VoiceSignalAnswer(sdp: '')],
          _ => const <VoiceSignal>[],
        })
          ObbyEventVoice(channel: callChannel, signal: answer),
        if (signal is VoiceSignalJoin && isAnswering)
          const ObbyEventCallOfferNeeded(channel: callChannel),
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

  Future<void> sendToBackground() =>
      hearLifecycle(const [.inactive, .hidden, .paused]);
  Future<void> bringBack() =>
      hearLifecycle(const [.hidden, .inactive, .resumed]);

  Future<void> hearLifecycle(List<AppLifecycleState> states) async {
    states.forEach(_tester.binding.handleAppLifecycleStateChanged);
    await settle();
  }

  /// The server says who is in the call.
  Future<void> show(
    List<VoiceParticipant> people, {
    VoiceRoomKind kind = .publish,
  }) async {
    _room = VoiceRoom(
      channel: callChannel,
      kind: kind,
      joined: true,
      participants: {
        for (final person in people) session.fold(person.nick): person,
      },
      tracks: const [],
    );
    await hearSignal(const VoiceSignalSilent());
  }

  /// These people turn their cameras on.
  Future<void> showPicturesOf(List<String> members) async {
    webRtc.sendPicturesOf(members);
    await hearSignal(
      VoiceSignalOffer(
        sdp: '',
        tracks: [
          for (final member in members)
            VoiceTrackHint(
              trackId: member,
              member: member,
              kind: 'video',
              mid: member,
            ),
        ],
      ),
    );
  }

  Future<void> hearSignal(VoiceSignal signal) =>
      hear(ObbyEventVoice(channel: callChannel, signal: signal));

  Future<void> hearEnd(CallEnd reason) =>
      hear(ObbyEventCallEnded(channel: callChannel, reason: reason));

  Future<void> hearThatWeAreInTheChannel() => hear(
    const ObbyEventModelChanged(
      change: ModelChangeChannelJoined(channel: callChannel),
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
    calls.join(session, callChannel);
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
