@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';

import '../../app/golden_app.dart';
import 'members_fixture.dart';
import 'people.dart';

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
      const Look(size: Size(320, 1600), textScale: 2, locale: Locale('de')),
    ),
    (
      'landscape',
      const Look(size: Size(800, 360), brightness: Brightness.light),
    ),
    ('tablet', const Look(size: Size(280, 820), locale: Locale('fr'))),
    ('right_to_left', const Look(direction: TextDirection.rtl)),
  ]) {
    testWidgets('list $name', (tester) async {
      await openMembers(
        tester,
        (await serverWith(tester, somePeople)).session,
        look: look,
        isDocked: name == 'tablet',
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/list_$name.png'),
      );
    });

    testWidgets('profile $name', (tester) async {
      await openProfile(tester, await bookworm(tester), look: look);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/profile_$name.png'),
      );
    });
  }

  for (final (name, look) in [
    ('phone_dark', const Look()),
    (
      'large_text',
      const Look(size: Size(320, 1600), textScale: 2, locale: Locale('de')),
    ),
    (
      'right_to_left',
      const Look(brightness: .light, direction: TextDirection.rtl),
    ),
  ]) {
    testWidgets('profile of a bot, $name', (tester) async {
      await openProfile(
        tester,
        await weatherBot(tester),
        nick: 'Weather',
        runnerOf: (_, command) => command.public ? () {} : null,
        look: look,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/profile_of_a_bot_$name.png'),
      );
    });
  }

  testWidgets('profile of who hides', (tester) async {
    final server = await serverWith(
      tester,
      somePeople,
      person: somePeople[4].person,
      onSend: (command) => [
        if (command is CommandWhois)
          const ObbyEventRawLine(
            message: RawMessage(
              tags: [],
              command: '401',
              params: ['maya', 'evil2', 'No such nick'],
            ),
          ),
      ],
    );
    await openProfile(tester, server, nick: 'evil2');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/profile_of_who_hides.png'),
    );
  });
}
