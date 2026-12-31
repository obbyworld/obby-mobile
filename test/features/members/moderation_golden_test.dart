@Tags(['golden'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/members/ban_sheet.dart';
import 'package:obby_mobile/features/members/invite_sheet.dart';
import 'package:obby_mobile/features/members/kick_sheet.dart';
import 'package:obby_mobile/features/members/rank_sheet.dart';

import '../../app/golden_app.dart';
import 'members_fixture.dart';
import 'moderation_fixture.dart';

typedef _Open = FutureOr<void> Function(BuildContext context, Moderated server);

Future<void> _ban(BuildContext context, Moderated server) =>
    showBanSheet(context, server.session, '#tea', 'ada', isSilence: false);

void main() {
  setUpAll(loadFonts);

  for (final (name, look, open) in <(String, Look, _Open)>[
    ('ban_phone_dark', const Look(), _ban),
    (
      'ban_phone_light',
      const Look(brightness: Brightness.light, locale: Locale('de')),
      _ban,
    ),
    (
      'ban_large_text',
      const Look(size: Size(320, 1600), textScale: 2, locale: Locale('de')),
      _ban,
    ),
    ('ban_landscape', const Look(size: Size(800, 360)), _ban),
    (
      'ban_tablet',
      const Look(size: Size(820, 1180), brightness: Brightness.light),
      _ban,
    ),
    ('ban_right_to_left', const Look(direction: TextDirection.rtl), _ban),
    (
      'mute',
      const Look(),
      (context, server) =>
          showBanSheet(context, server.session, '#tea', 'bob', isSilence: true),
    ),
    (
      'kick_refused',
      const Look(),
      (context, server) =>
          showKickSheet(context, server.session, '#tea', 'ada'),
    ),
    (
      'ranks',
      const Look(),
      (context, server) =>
          showRankSheet(context, server.session, '#tea', 'bob'),
    ),
    (
      'invite',
      const Look(),
      (context, server) => showInviteSheet(
        context,
        server.session,
        '#tea',
        address: .to('#tea', host: 'irc.example', port: 6697, isSecure: true),
      ),
    ),
  ]) {
    testWidgets(name, (tester) async {
      final server = await Moderated.start(tester);
      await openSheet(tester, (context) => open(context, server), look: look);
      if (name == 'kick_refused') {
        server.answers = (_) => [
          refused('972', ['maya', 'KICK', 'ada is a channel admin']),
        ];
        await tester.tap(find.text('Kick user'));
        await settle(tester);
      }
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/moderation_$name.png'),
      );
    });
  }
}
