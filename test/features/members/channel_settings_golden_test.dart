@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/members/channel_settings/channel_settings_page.dart';
import 'package:obby_mobile/features/members/channel_settings/mask_list_page.dart';

import '../../app/golden_app.dart';
import 'channel_settings_fixture.dart';
import 'members_fixture.dart';
import 'moderation_fixture.dart';

void main() {
  setUpAll(loadFonts);

  Future<TeaRoom> open(
    WidgetTester tester,
    Look look, {
    Widget Function(TeaRoom room)? page,
  }) async {
    final room = await TeaRoom.start(
      tester,
      modes: const {'n': null, 't': null, 'k': 'teapot', 'f': '[1t#d]:10'},
    );
    room.lists['b'] = [
      const ListedMask(
        mask: '~quiet:*!*@E925565C8.12058D86.very-long-host-name.IP',
        by: 'maya!u@h',
        setMs: 1767000000000,
      ),
      const ListedMask(mask: '~time:1440:~account:bob_1', by: 'ada'),
      const ListedMask(mask: 'bob!*@*'),
      const ListedMask(mask: '~quiet:*!*@*.example.org', by: 'ada'),
    ];
    await openSheet(
      tester,
      (context) => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Directionality(
            textDirection: look.direction ?? TextDirection.ltr,
            child:
                page?.call(room) ??
                ChannelSettingsPage(
                  room.server.session,
                  '#tea',
                  pictureBuilder: (_, _, fallback) => fallback,
                ),
          ),
        ),
      ),
      look: look,
    );
    await tester.pumpAndSettle();
    return room;
  }

  Future<void> matches(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/channel_settings_$name.png'),
  );

  const long = Size(360, 1900);
  for (final (name, look) in [
    ('phone_dark', const Look(size: long)),
    (
      'phone_light',
      const Look(
        size: long,
        brightness: Brightness.light,
        locale: Locale('de'),
      ),
    ),
    (
      'large_text',
      const Look(size: Size(320, 3600), textScale: 2, locale: Locale('fr')),
    ),
    ('landscape', const Look(size: Size(800, 360))),
    (
      'tablet',
      const Look(size: Size(1180, 1600), brightness: Brightness.light),
    ),
    ('right_to_left', const Look(size: long, direction: TextDirection.rtl)),
  ]) {
    testWidgets(name, (tester) async {
      await open(tester, look);
      await matches(name);
    });
  }

  testWidgets('advanced', (tester) async {
    await open(tester, const Look(size: Size(360, 2900)));
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await matches('advanced');
  });

  testWidgets('what is wrong shows at its field', (tester) async {
    EditableText.debugDeterministicCursor = true;
    addTearDown(() => EditableText.debugDeterministicCursor = false);
    final room = await open(tester, const Look());
    room.refuses['f'] = refused('974', [
      'maya',
      'f',
      'Invalid flood parameters',
    ]);
    await tester.scrollUntilVisible(
      find.text('30 seconds'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('30 seconds'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    await tester.pumpAndSettle();
    await matches('problem');
  });

  for (final (name, look) in [
    ('phone', const Look()),
    ('light', const Look(brightness: Brightness.light, locale: Locale('de'))),
    (
      'large_text',
      const Look(size: Size(320, 1400), textScale: 2, locale: Locale('fr')),
    ),
    ('right_to_left', const Look(direction: TextDirection.rtl)),
  ]) {
    testWidgets('bans $name', (tester) async {
      await open(
        tester,
        look,
        page: (room) => MaskListPage(
          room.server.session,
          '#tea',
          namedModes.first,
          mayChange: true,
        ),
      );
      await tester.enterText(find.byType(TextField), 'cafe.example.org');
      await tester.pumpAndSettle();
      await matches('bans_$name');
    });
  }
}
