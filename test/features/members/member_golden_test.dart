@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/golden_app.dart';
import 'member_list_fixture.dart';
import 'people.dart';

void main() {
  setUpAll(loadFonts);

  for (final (name, size, brightness, textScale, language, direction) in [
    ('phone_dark', const Size(360, 800), Brightness.dark, 1.0, 'en', null),
    ('phone_light', const Size(360, 800), Brightness.light, 1.0, 'de', null),
    ('large_text', const Size(320, 1200), Brightness.dark, 2.0, 'de', null),
    ('landscape', const Size(800, 360), Brightness.light, 1.0, 'en', null),
    ('tablet', const Size(280, 820), Brightness.dark, 1.0, 'fr', null),
    (
      'right_to_left',
      const Size(360, 800),
      Brightness.dark,
      1.0,
      'en',
      TextDirection.rtl,
    ),
  ]) {
    testWidgets('list $name', (tester) async {
      await openMembers(
        tester,
        (await serverWith(tester, somePeople)).session,
        size: size,
        brightness: brightness,
        textScale: textScale,
        locale: Locale(language),
        direction: direction,
        isDocked: name == 'tablet',
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/list_$name.png'),
      );
    });
  }
}
