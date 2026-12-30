import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Compares a sheet on each window that shapes it.
void compareSheet(
  String name, {
  required String title,
  required Future<Widget> Function(WidgetTester tester) sheet,
  Future<void> Function(WidgetTester tester)? before,
}) {
  for (final (window, size, brightness, textScale) in [
    ('phone', const Size(360, 800), Brightness.dark, 1.0),
    ('tablet', const Size(800, 800), Brightness.light, 1.0),
    ('large_text', const Size(320, 800), Brightness.dark, 2.0),
  ]) {
    testWidgets('$name, $window', (tester) async {
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = size * 2;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final child = await tester.runAsync(() => sheet(tester));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: obbyTheme(brightness),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: const Scaffold(),
        ),
      );
      showObbySheet<void>(
        tester.element(find.byType(Scaffold)),
        title: title,
        child: child!,
      ).ignore();
      await tester.pumpAndSettle();
      await before?.call(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_$window.png'),
      );
    });
  }
}
