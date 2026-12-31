@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/profile/profile_page.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

import '../../app/golden_app.dart';
import '../chat/composer/composer_fixture.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> show(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = Brightness.dark,
    double textScale = 1,
    String locale = 'en',
    TextDirection direction = TextDirection.ltr,
    bool isExtended = true,
  }) async {
    final engine = await ComposerFixture.start(tester);
    await engine.know(
      caps: [
        const Capability(name: 'setname'),
        if (isExtended)
          const Capability(
            name: 'draft/metadata-2',
            value: 'max-value-bytes=9',
          ),
      ],
      isupport: const {'BOT': 'B', 'NICKLEN': '9'},
      metadata: const {
        'display-name': 'Ada Lovelace',
        'color': '#4cc38a',
        'status': 'at sea',
        'pronouns': 'she/her',
      },
    );
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = size * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider.value(
        value: engine.values,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: obbyTheme(brightness),
          locale: Locale(locale),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          builder: (context, page) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Directionality(textDirection: direction, child: page!),
          ),
          home: ProfilePage(
            engine.session,
            pictureBuilder: (_, _, fallback) => fallback,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> matches(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/profile_$name.png'),
  );

  for (final (name, size, brightness, textScale, locale, direction) in [
    (
      'phone',
      const Size(360, 1000),
      Brightness.dark,
      1.0,
      'en',
      TextDirection.ltr,
    ),
    (
      'landscape',
      const Size(800, 360),
      Brightness.light,
      1.0,
      'en',
      TextDirection.ltr,
    ),
    (
      'tablet',
      const Size(1180, 1000),
      Brightness.light,
      1.0,
      'en',
      TextDirection.ltr,
    ),
    (
      'large_text',
      const Size(320, 1600),
      Brightness.light,
      2.0,
      'fr',
      TextDirection.ltr,
    ),
    (
      'right_to_left',
      const Size(360, 1000),
      Brightness.dark,
      1.0,
      'en',
      TextDirection.rtl,
    ),
  ]) {
    testWidgets(name, (tester) async {
      await show(
        tester,
        size: size,
        brightness: brightness,
        textScale: textScale,
        locale: locale,
        direction: direction,
      );
      await matches(name);
    });
  }

  testWidgets('what is wrong shows at its field', (tester) async {
    await show(tester, size: const Size(360, 1000));
    await tester.enterText(find.widgetWithText(TextField, 'Status'), 'x' * 10);
    await tester.enterText(find.widgetWithText(TextField, 'Homepage'), 'here');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await matches('problems');
  });

  testWidgets('without the extension only the names are there', (tester) async {
    await show(tester, size: const Size(360, 640), isExtended: false);
    await matches('unavailable');
  });
}
