@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/features/servers/certificate_check.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../app/golden_app.dart';

/// The sheets of a server, each on the window sizes that shape it.
void main() {
  setUpAll(loadFonts);

  void compare(
    String name, {
    required String title,
    required Widget Function() sheet,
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
          child: sheet(),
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

  compare(
    'certificate',
    title: 'Check the certificate',
    sheet: () => CertificateCheck(
      UntrustedCertificate(
        id: '',
        fingerprint: '3f9a0c7be1' * 6 + '02d4',
        subject: '/CN=irc.fernwood.example',
        issuer: '/CN=Fernwood Local Authority',
        validFrom: DateTime(2020),
        validUntil: DateTime(2024, 6),
      ),
      host: 'irc.fernwood.example',
      hasChanged: true,
      onTrust: () {},
    ),
  );
}
