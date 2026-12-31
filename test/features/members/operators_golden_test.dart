@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/members/operators/bot_list.dart';
import 'package:obby_mobile/features/members/operators/operator_sheet.dart';

import '../../app/golden_app.dart';
import 'members_fixture.dart';
import 'moderation_fixture.dart';
import 'operators_fixture.dart';

void main() {
  setUpAll(loadFonts);

  for (final (name, look) in [
    ('phone_dark', const Look()),
    (
      'phone_light',
      const Look(brightness: Brightness.light, locale: Locale('de')),
    ),
    (
      'large_text',
      const Look(size: Size(320, 1000), textScale: 2, locale: Locale('de')),
    ),
    ('tablet', const Look(size: Size(820, 1180), brightness: Brightness.light)),
    ('landscape', const Look(size: Size(800, 360))),
    ('right_to_left', const Look(direction: TextDirection.rtl)),
  ]) {
    testWidgets('login_$name', (tester) async {
      EditableText.debugDeterministicCursor = true;
      addTearDown(() => EditableText.debugDeterministicCursor = false);
      final server = await Bots.start(tester, isSecure: name != 'phone_light');
      await openSheet(
        tester,
        (context) => showOperatorSheet(context, server.session),
        look: look,
      );
      await _matches('operator_login_$name');
    });

    testWidgets('bots_$name', (tester) async {
      final server = await Bots.start(tester);
      await openSheet(
        tester,
        (context) => showBotList(context, server.session, (_) {}),
        look: look,
      );
      await _matches('operator_bots_$name');
      await tester.tap(find.text('helper'));
      await settle(tester);
      await _matches('operator_bot_$name');
      if (name != 'phone_dark') return;
      await tester.tap(find.text('Delete bot'));
      await settle(tester);
      await _matches('operator_bot_delete');
    });
  }

  testWidgets('config', (tester) async {
    final server = await Bots.start(tester);
    await openSheet(
      tester,
      (context) => showBotList(context, server.session, (_) {}),
    );
    await tester.tap(find.text('weather'));
    await settle(tester);
    await _matches('operator_bot_config');
  });
}

Future<void> _matches(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('goldens/$name.png'),
);
