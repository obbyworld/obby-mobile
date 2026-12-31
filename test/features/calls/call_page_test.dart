import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/features/calls/call_tile.dart';
import 'package:obby_mobile/features/calls/picture_view.dart';

import '../../engine/calls/call_stage.dart';
import '../members/members_fixture.dart' show Look;
import 'call_page_fixture.dart';

void main() {
  Finder tileOf(String nick) =>
      find.ancestor(of: find.text(nick), matching: find.byType(CallTile));
  Finder inTile(String nick, IconData icon) =>
      find.descendant(of: tileOf(nick), matching: find.byIcon(icon));

  testWidgets('everybody in the call is shown, whatever we know of them', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.show([
      caller('ada'),
      caller('iris', mic: .off),
      caller('theo', mic: null),
      caller('maya'),
    ]);
    expect(find.text('4 in call'), findsOne);
    expect(inTile('ada', Icons.mic_rounded), findsOne);
    expect(inTile('iris', Icons.mic_off_rounded), findsOne);
    expect(tileOf('theo'), findsOne);
    expect(inTile('theo', Icons.mic_rounded), findsNothing);
    expect(inTile('theo', Icons.mic_off_rounded), findsNothing);
    await stage.show([caller('theo', mic: null, speaking: .on)]);
    expect(inTile('theo', Icons.mic_rounded), findsOne);
  });

  testWidgets('the microphone button says what leaves the phone', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final stage = await CallStage.start(tester);
    await stage.join();
    await openCall(tester, stage);
    final button = find.byTooltip('Microphone');
    expect(
      tester.getSemantics(button),
      isSemantics(isToggled: false, hasToggledState: true),
    );
    await stage.connect();
    expect(
      tester.getSemantics(button),
      isSemantics(isToggled: true, hasToggledState: true),
    );
    await tester.tap(button);
    await stage.settle();
    expect(stage.webRtc.sent, isEmpty);
    expect(
      tester.getSemantics(button),
      isSemantics(isToggled: false, hasToggledState: true),
    );
    expect(inTile('maya', Icons.mic_off_rounded), findsOne);
    semantics.dispose();
  });

  testWidgets('the reader chooses where the sound comes out', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    final button = find.byTooltip('Sound output');
    Map<String, Object> device(String route, {bool isUsed = false}) => {
      'route': route,
      'name': route == 'bluetooth' ? 'Buds' : '',
      'isUsed': isUsed,
    };
    await stage.hearPhone('devices', [device('speaker', isUsed: true)]);
    await tester.pump();
    expect(button, findsNothing);
    await stage.hearPhone('devices', [
      device('speaker', isUsed: true),
      device('earpiece'),
    ]);
    await tester.pump();
    await tester.tap(button);
    expect(stage.toldPhone.last.arguments, 'earpiece');
    await stage.hearPhone('devices', [
      device('speaker'),
      device('earpiece', isUsed: true),
      device('bluetooth'),
    ]);
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buds'));
    await tester.pumpAndSettle();
    expect(stage.toldPhone.last.arguments, 'bluetooth');
  });

  testWidgets('the phone shows the call in the language of the reader', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await openCall(
      tester,
      stage,
      isPageOpen: false,
      look: const Look(locale: Locale('de')),
    );
    await stage.join();
    expect(stage.shownByPhone, containsPair('title', 'Sprachanruf'));
  });

  testWidgets('the phone stays on while the page shows a picture', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    Iterable<Object?> asked() => stage.toldPhone
        .where((it) => it.method == 'keepScreenOn')
        .map((it) => it.arguments);
    await stage.joinAndConnect();
    await stage.show([caller('ada', video: .on)]);
    await openCall(tester, stage);
    expect(asked(), isEmpty);
    await stage.showPicturesOf(['ada']);
    expect(asked(), [true]);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(asked(), [true, false]);
  });

  testWidgets('sharing the screen shows wherever the reader goes', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    final button = find.byTooltip('Share screen');
    await tester.tap(button);
    await stage.settle();
    await tester.pump();
    expect(stage.webRtc.sent, contains('screen'));
    expect(find.byIcon(Icons.screen_share_rounded), findsNWidgets(2));
    expect(find.byType(PictureView), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(button);
    await stage.settle();
    await tester.pump();
    expect(stage.webRtc.sent, {'microphone'});
    expect(button, findsNothing);
  });

  testWidgets('there is no way to share the screen where we cannot', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    expect(find.byTooltip('Share screen'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'without the permission the page says what to do and leads there',
    (tester) async {
      final stage = await CallStage.start(tester);
      stage.webRtc.refusal = 'NotAllowedError';
      await stage.joinAndConnect();
      await openCall(tester, stage);
      expect(
        find.text('Allow microphone access in settings to talk'),
        findsOne,
      );
      expect(inTile('maya', Icons.mic_off_rounded), findsOne);
      await tester.tap(find.text('Open settings'));
      expect(stage.toldPhone.last.method, 'openSettings');
    },
  );

  testWidgets('a camera that fails has nothing to set', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    stage.webRtc.refusal = 'NotReadableError';
    stage.call.picture.wish = .camera;
    await stage.settle();
    expect(find.byTooltip('Close'), findsOne);
    expect(find.text('Open settings'), findsNothing);
  });

  testWidgets('only pictures on the screen are drawn', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    final nicks = [for (var i = 0; i < 24; i++) 'person$i'];
    await openCall(tester, stage);
    await stage.show([for (final nick in nicks) caller(nick, video: .on)]);
    await stage.showPicturesOf(nicks);
    await tester.pump();
    final shown = tester.widgetList(find.byType(PictureView)).length;
    expect(shown, inInclusiveRange(4, 14));
    expect(stage.webRtc.drawn, hasLength(shown));

    await tester.drag(find.byType(GridView), const Offset(0, -3000));
    await stage.settle();
    expect(find.text('person23'), findsOne);
    expect(stage.webRtc.drawn, hasLength(lessThan(15)));

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await stage.settle();
    expect(stage.webRtc.drawn, isEmpty);
    expect(stage.phase, isA<CallRunning>());
  });

  testWidgets('a picture that was turned off is not shown any more', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.showPicturesOf(['ada']);
    await stage.show([caller('ada', video: .on)]);
    expect(find.byType(PictureView), findsOne);
    await stage.show([caller('ada', video: .off)]);
    expect(find.byType(PictureView), findsNothing);
  });

  testWidgets('a tap on a picture gives it the whole screen and back', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.showPicturesOf(['ada']);
    await stage.show([caller('ada', screen: .on), caller('iris')]);
    await tester.tap(tileOf('ada'));
    await stage.settle();
    expect(find.byType(CallTile), findsOne);
    await tester.tap(tileOf('ada'));
    await stage.settle();
    expect(find.byType(CallTile), findsNWidgets(3));
  });

  testWidgets('a channel that calls itself something else shows both names', (
    tester,
  ) async {
    final stage = await CallStage.start(
      tester,
      metadata: const {'display-name': 'Tea time'},
    );
    await stage.joinAndConnect();
    await openCall(tester, stage, isPageOpen: false);
    expect(find.text('Tea time'), findsOne);
    expect(find.textContaining('^talk · '), findsOne);
  });

  testWidgets('leaving the page keeps the call, and the bar leaves it', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Another chat'), findsOne);
    await tester.tap(find.byTooltip('Microphone'));
    await stage.settle();
    expect(stage.webRtc.sent, isEmpty);
    await tester.tap(find.text('talk'));
    await tester.pumpAndSettle();
    expect(find.text('Another chat'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Leave call'));
    await tester.pumpAndSettle();
    expect(stage.calls.current.value, isNull);
    expect(find.text('talk'), findsNothing);
  });

  testWidgets('leaving on the bar while the page closes keeps the chat', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(tester.getCenter(find.byTooltip('Leave call').first));
    await tester.pumpAndSettle();
    expect(stage.calls.current.value, isNull);
    expect(find.text('Another chat'), findsOne);
  });

  testWidgets('the bar shows the camera while it is on', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage, isPageOpen: false);
    expect(find.byTooltip('Camera'), findsNothing);
    stage.call.picture.wish = .camera;
    await stage.settle();
    await tester.tap(find.byTooltip('Camera'));
    await stage.settle();
    expect(stage.webRtc.sent, {'microphone'});
    expect(find.byTooltip('Camera'), findsNothing);
  });

  testWidgets('one person speaking redraws nobody else', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    CallTile shown(String nick) => tester.widget(tileOf(nick));
    await stage.show([caller('ada'), caller('iris')]);
    final (ada, iris) = (shown('ada'), shown('iris'));
    await stage.show([caller('ada', speaking: .on), caller('iris')]);
    expect(shown('ada').caller.isSpeaking, isTrue);
    expect(shown('ada'), isNot(same(ada)));
    expect(shown('iris'), same(iris));
  });

  testWidgets('a microphone that another app took says so while it lasts', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    stage.call.sound.isTaken = true;
    await stage.settle();
    expect(find.text('The microphone is in use elsewhere'), findsOne);
    expect(find.byTooltip('Close'), findsNothing);
    expect(inTile('maya', Icons.mic_off_rounded), findsOne);
    stage.call.sound.isTaken = false;
    await stage.settle();
    expect(find.text('The microphone is in use elsewhere'), findsNothing);
  });

  testWidgets('a note about the microphone stays closed', (tester) async {
    final stage = await CallStage.start(tester);
    stage.webRtc.refusal = 'NotAllowedError';
    await stage.joinAndConnect();
    await openCall(tester, stage);
    final note = find.text('Allow microphone access in settings to talk');
    await tester.tap(find.byTooltip('Close'));
    await stage.settle();
    expect(note, findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('talk'));
    await tester.pumpAndSettle();
    await stage.hearEnd(const CallEndDisconnected());
    await stage.hearThatWeAreInTheChannel();
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(note, findsNothing);
  });

  for (final size in const [Size(640, 320), Size(568, 320), Size(320, 568)]) {
    testWidgets('large text, notes and viewers fit $size', (tester) async {
      final stage = await CallStage.start(tester);
      stage.webRtc.refusal = 'NotAllowedError';
      await stage.joinAndConnect();
      await openCall(tester, stage, look: Look(size: size, textScale: 2));
      stage.call.picture.wish = .camera;
      await stage.show(kind: .stream, [
        caller('maya'),
        caller('iris', role: .viewer),
      ]);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(tileOf('maya')).shortestSide, greaterThan(48));
    });
  }

  testWidgets('who came later may not send others to the viewers', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    stage.earlier = ['ada'];
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.show(kind: .stream, [caller('ada'), caller('maya')]);
    await tester.tap(tileOf('ada'));
    await tester.pumpAndSettle();
    expect(find.text('Demote to viewer'), findsNothing);
    await tester.tap(tileOf('maya'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demote to viewer'));
    await stage.settle();
    expect((stage.said.last as VoiceSignalDemote).target, 'maya');
  });

  testWidgets('the page closes when the reader leaves the call', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await tester.tap(find.byTooltip('Leave call'));
    await tester.pumpAndSettle();
    expect(find.text('Another chat'), findsOne);
  });

  testWidgets('the page asks before another machine sees our address', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, relay: 'turn:192.0.2.7');
    await stage.join();
    await openCall(tester, stage);
    expect(
      find.textContaining('irc.example.org sends the call through 192.0.2.7'),
      findsOne,
    );
    expect(stage.webRtc.connections, isEmpty);
    await tester.runAsync(() => tester.tap(find.text('Join call')));
    await stage.settle();
    expect(stage.webRtc.connections, hasLength(1));
  });

  testWidgets('a lost call says that it comes back, and can be left', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.hearEnd(const CallEndDisconnected());
    expect(find.text('Reconnecting'), findsOne);
    expect(find.byTooltip('Leave call'), findsOne);
    await tester.pump(const Duration(seconds: 31));
    expect(find.text('The call lost its connection'), findsOne);
    await tester.tap(find.text('Join again'));
    await stage.settle();
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
  });

  testWidgets('the bar shows a microphone turned off while a call was lost', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.hearEnd(const CallEndDisconnected());
    await tester.tap(find.byTooltip('Microphone'));
    await stage.settle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Another chat'), findsOne);
    expect(find.byIcon(Icons.mic_off_rounded), findsOne);
    expect(find.byIcon(Icons.mic_rounded), findsNothing);
  });

  testWidgets('the bar says why a call is over until the reader saw it', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage, isPageOpen: false);
    await stage.hearEnd(const CallEndKicked(by: 'ada'));
    expect(find.text('talk: You were removed from the channel'), findsOne);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    expect(find.textContaining('talk'), findsNothing);
  });

  testWidgets('who only watches has no microphone and can raise a hand', (
    tester,
  ) async {
    final stage = await CallStage.start(tester, role: .viewer);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.show(kind: .stream, [
      caller('ada'),
      caller('maya', role: .viewer),
    ]);
    expect(find.byTooltip('Microphone'), findsNothing);
    expect(find.text('Viewers (1)'), findsOne);
    await tester.tap(find.byTooltip('Raise hand'));
    await stage.settle();
    expect((stage.said.last as VoiceSignalHand).state, OnOff.on);
    await stage.show(kind: .stream, [caller('maya', role: .viewer, hand: .on)]);
    await tester.tap(find.byTooltip('Lower hand'));
    await stage.settle();
    expect((stage.said.last as VoiceSignalHand).state, OnOff.off);
  });

  testWidgets('who streams invites a viewer', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.show(kind: .stream, [
      caller('maya'),
      caller('iris', role: .viewer),
    ]);
    await tester.tap(find.text('iris'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Invite to stream'));
    await stage.settle();
    expect((stage.said.last as VoiceSignalPromote).target, 'iris');
    await stage.hearSignal(const VoiceSignalError(error: 'max 3 streamers'));
    expect(
      find.text('The call server refused the request. Try again in a moment.'),
      findsOne,
    );
  });

  testWidgets('a reaction shows for a moment and is never a text', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await openCall(tester, stage);
    await stage.show([caller('ada')]);
    await stage.hearSignal(const VoiceSignalReact(member: 'Ada', emoji: '🎉x'));
    expect(find.text('🎉'), findsOne);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('🎉'), findsNothing);
  });

  testWidgets('every button fits a finger on the smallest phone', (
    tester,
  ) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.hearPhone('devices', [
      {'route': 'speaker', 'name': '', 'isUsed': true},
      {'route': 'earpiece', 'name': '', 'isUsed': false},
    ]);
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      await openCall(tester, stage, look: Look(size: size, textScale: 2));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
  });
}
