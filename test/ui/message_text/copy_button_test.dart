import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

void main() {
  testWidgets('a secret can be copied only where the system keeps it private', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        localizationsDelegates: L10n.localizationsDelegates,
        home: const Material(child: CopyButton('JBSWY3DP', isSecret: true)),
      ),
    );
    final isPhone = defaultTargetPlatform != TargetPlatform.macOS;
    expect(find.byType(IconButton), isPhone ? findsOne : findsNothing);
  }, variant: const TargetPlatformVariant({.android, .iOS, .macOS}));
}
