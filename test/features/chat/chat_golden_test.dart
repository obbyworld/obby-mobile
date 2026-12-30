@Tags(['golden'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/messages.dart';

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Recursive', 'assets/fonts/Recursive.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  for (final (look, size, brightness, scale, language) in [
    ('phone_dark', const Size(360, 800), Brightness.dark, 1.0, 'en'),
    ('phone_light', const Size(360, 800), Brightness.light, 1.0, 'en'),
    ('phone_large_text', const Size(320, 1400), Brightness.dark, 2.0, 'en'),
    ('landscape', const Size(800, 360), Brightness.dark, 1.0, 'de'),
    ('phone_long_run', const Size(360, 700), Brightness.light, 1.0, 'en'),
    ('phone_long_run_large', const Size(360, 1200), Brightness.dark, 2.0, 'en'),
    ('phone_right_to_left', const Size(360, 800), Brightness.dark, 1.0, 'en'),
    ('tablet_light', const Size(1180, 820), Brightness.light, 1.0, 'en'),
  ]) {
    testWidgets(look, (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: obbyTheme(brightness),
          locale: Locale(language),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Directionality(
            textDirection: look.endsWith('right_to_left')
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: Scaffold(
              body: ChatDemo(
                messages: look.contains('long_run')
                    ? demoLongRun
                    : demoMessages,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$look.png'),
      );
    });
  }
}
