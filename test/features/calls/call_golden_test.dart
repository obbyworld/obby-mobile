@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';

import '../../app/golden_app.dart';
import '../../engine/calls/call_stage.dart';
import '../members/members_fixture.dart' show Look;
import 'call_page_fixture.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> compare(WidgetTester tester, String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  final group = [
    caller('ada', speaking: .on),
    caller('iris', mic: .off, hand: .on),
    caller('theo', mic: null),
    caller('somebody_with_a_long_name', mic: .off),
    caller('maya'),
  ];
  for (final (name, look) in const [
    ('phone_dark', Look()),
    ('phone_light', Look(brightness: Brightness.light, locale: Locale('de'))),
    ('large_text', Look(size: Size(320, 640), textScale: 2)),
    ('landscape', Look(size: Size(800, 360), brightness: Brightness.light)),
    ('tablet', Look(size: Size(1180, 820))),
    ('right_to_left', Look(size: Size(800, 360), direction: TextDirection.rtl)),
  ]) {
    testWidgets('call $name', (tester) async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      await stage.hearPhone('devices', [
        {'route': 'speaker', 'name': '', 'isUsed': true},
        {'route': 'earpiece', 'name': '', 'isUsed': false},
      ]);
      await openCall(tester, stage, look: look);
      await stage.show(group);
      await stage.hearSignal(
        const VoiceSignalReact(member: 'theo', emoji: '👏'),
      );
      await compare(tester, 'call_$name');
    });
  }

  testWidgets('a full call', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.show([
      for (var i = 1; i < 25; i++) caller('person$i', mic: .off),
      caller('maya'),
    ]);
    await compare(tester, 'call_full');
  });

  testWidgets('own camera and a call for two', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await openCall(tester, stage);
    await stage.showPicturesOf(['ada']);
    await stage.show([caller('ada', video: .on), caller('maya')]);
    await compare(tester, 'call_camera');
    stage.calls.leave();
  });

  testWidgets('a stream', (tester) async {
    final stage = await CallStage.start(tester, role: .viewer);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.show(kind: .stream, [
      caller('ada', speaking: .on),
      caller('iris', role: .viewer),
      caller('theo', role: .viewer, hand: .on),
      caller('maya', role: .viewer),
    ]);
    await compare(tester, 'call_stream');
  });

  for (final brightness in Brightness.values) {
    testWidgets('the bar ${brightness.name}', (tester) async {
      final stage = await CallStage.start(tester);
      await stage.joinAndConnect();
      await openCall(
        tester,
        stage,
        isPageOpen: false,
        look: Look(size: const Size(360, 240), brightness: brightness),
      );
      await compare(tester, 'bar_${brightness.name}');
    });
  }

  testWidgets('the bar when a call is over', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearEnd(const CallEndKicked());
    await openCall(
      tester,
      stage,
      isPageOpen: false,
      look: const Look(size: Size(360, 240)),
    );
    await compare(tester, 'bar_over');
  });

  testWidgets('the bar with the camera on', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    stage.call.picture.wish = .camera;
    await openCall(
      tester,
      stage,
      isPageOpen: false,
      look: const Look(size: Size(320, 240), textScale: 2),
    );
    await compare(tester, 'bar_camera');
    stage.calls.leave();
  });

  testWidgets('the question for a direct call', (tester) async {
    final stage = await CallStage.start(tester, hasRelay: false);
    await stage.join();
    await openCall(tester, stage);
    await compare(tester, 'question_direct');
  });

  testWidgets('notes and viewers in a low window', (tester) async {
    final stage = await CallStage.start(tester);
    stage.webRtc.refusal = 'NotAllowedError';
    await stage.joinAndConnect();
    await openCall(
      tester,
      stage,
      look: const Look(size: Size(640, 320), textScale: 2),
    );
    stage.call.picture.wish = .camera;
    await stage.show(kind: .stream, [
      caller('maya'),
      caller('iris', role: .viewer),
    ]);
    await compare(tester, 'notes_low');
  });

  testWidgets('the question for the relay', (tester) async {
    final stage = await CallStage.start(tester, relay: 'turn:192.0.2.7');
    await stage.join();
    await openCall(tester, stage);
    await compare(tester, 'question');
  });

  testWidgets('no permission for the microphone', (tester) async {
    final stage = await CallStage.start(tester);
    stage.webRtc.refusal = 'NotAllowedError';
    await stage.joinAndConnect();
    await openCall(
      tester,
      stage,
      look: const Look(size: Size(800, 360), textScale: 1.5),
    );
    await compare(tester, 'no_microphone');
  });
}
