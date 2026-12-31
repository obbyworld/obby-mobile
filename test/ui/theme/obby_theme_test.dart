import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

void main() {
  testWidgets('the app fades when the brightness of the system changes', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.light),
        darkTheme: obbyTheme(Brightness.dark),
        home: const Scaffold(),
      ),
    );
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
