@Tags(['golden'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_picker.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Recursive', 'assets/fonts/Recursive.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  for (final (look, size, brightness, scale) in [
    ('phone_dark', const Size(360, 800), Brightness.dark, 1.0),
    ('phone_large_text', const Size(320, 800), Brightness.light, 2.0),
    ('tablet_light', const Size(1180, 820), Brightness.light, 1.0),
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
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => pickEmoji(
                  context,
                  recent: ValueNotifier(const ['👍', '🎉', '❤️', '😂']),
                  tone: ValueNotifier(0),
                  chosen: const {'👍'},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$look.png'),
      );
    });
  }
}
