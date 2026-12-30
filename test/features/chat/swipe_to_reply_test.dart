import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/panes/pane_pager.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/messages.dart';

void main() {
  late PaneController panes;
  var replies = 0;

  Future<void> show(
    WidgetTester tester, {
    bool swipesToReply = true,
    TextDirection direction = TextDirection.ltr,
    String? msgid = 'a',
    String text = 'A line that is long enough for a finger.',
  }) async {
    replies = 0;
    panes = PaneController(vsync: tester)..show(Pane.chat);
    addTearDown(panes.dispose);
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scope = demoScope(
      swipesToReply: swipesToReply,
      onReply: (_) => replies++,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Directionality(
          textDirection: direction,
          child: PanePager(
            controller: panes,
            listWidth: PaneLayout.minListWidth,
            onListWidthChanged: (_) {},
            list: const SizedBox.expand(),
            side: const SizedBox.expand(),
            chat: ListView(
              children: [
                for (final line in linesOf(
                  demoSaved([demoMessage('ada', text, msgid: msgid)]),
                  fold: scope.fold,
                  shows: (_) => true,
                ))
                  ChatRow(line, scope: scope),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<TestGesture> drag(WidgetTester tester, Offset by) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MessageText)),
    );
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(by / 10);
      await tester.pump(const Duration(milliseconds: 16));
    }
    return gesture;
  }

  for (final (direction, sign) in [
    (TextDirection.ltr, -1.0),
    (TextDirection.rtl, 1.0),
  ]) {
    testWidgets('a long pull replies in ${direction.name}', (tester) async {
      await show(tester, direction: direction);
      final start = tester.getTopLeft(find.byType(MessageText)).dx;
      final gesture = await drag(tester, Offset(sign * 200, 10));
      expect(
        tester.getTopLeft(find.byType(MessageText)).dx - start,
        closeTo(sign * 80, 0.1),
      );
      expect(replies, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(replies, 1);
      expect(tester.getTopLeft(find.byType(MessageText)).dx, start);
      expect(panes.pane, Pane.chat);
    });

    testWidgets('the other way still opens the list in ${direction.name}', (
      tester,
    ) async {
      await show(tester, direction: direction);
      final gesture = await drag(tester, Offset(-sign * 300, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(replies, 0);
      expect(panes.pane, Pane.list);
    });
  }

  testWidgets('a pull that comes back does nothing', (tester) async {
    await show(tester);
    final gesture = await drag(tester, const Offset(-120, 0));
    await gesture.moveBy(const Offset(90, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(replies, 0);
    expect(panes.pane, Pane.chat);
  });

  testWidgets('a touch that the system takes away does nothing', (
    tester,
  ) async {
    await show(tester);
    final start = tester.getTopLeft(find.byType(MessageText)).dx;
    final gesture = await drag(tester, const Offset(-200, 0));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(replies, 0);
    expect(tester.getTopLeft(find.byType(MessageText)).dx, start);
  });

  testWidgets('a slanted scroll scrolls', (tester) async {
    await show(tester);
    final top = tester.getTopLeft(find.byType(MessageText));
    final gesture = await drag(tester, const Offset(-60, -80));
    expect(tester.getTopLeft(find.byType(MessageText)).dx, top.dx);
    expect(
      tester.getTopLeft(find.byType(MessageText)).dy,
      lessThan(top.dy - 20),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(replies, 0);
  });

  testWidgets('wide code keeps its own scrolling', (tester) async {
    await show(tester, text: '```\n${'wide ' * 100}\n```');
    final gesture = await drag(tester, const Offset(-200, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(replies, 0);
    expect(panes.pane, Pane.chat);
  });

  for (final (what, swipes, msgid) in [
    ('with the setting off', false, 'a'),
    ('on a message without an id', true, null),
  ]) {
    testWidgets('$what the swipe opens the members', (tester) async {
      await show(tester, swipesToReply: swipes, msgid: msgid);
      final gesture = await drag(tester, const Offset(-300, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(replies, 0);
      expect(panes.pane, Pane.side);
    });
  }
}
