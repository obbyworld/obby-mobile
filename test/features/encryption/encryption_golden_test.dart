@Tags(['golden'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/features/encryption/encryption_lock.dart';
import 'package:obby_mobile/features/encryption/encryption_sheet.dart';
import 'package:obby_mobile/features/encryption/encryption_strip.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/channels.dart';
import 'encryption_states.dart';

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Recursive', 'assets/fonts/Recursive.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  Future<void> show(
    WidgetTester tester,
    Size size,
    Widget child, {
    Brightness brightness = Brightness.dark,
    double scale = 1,
    Locale locale = const Locale('en'),
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: obbyTheme(brightness),
        locale: locale,
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        builder: (context, child) =>
            Directionality(textDirection: direction, child: child!),
        home: Scaffold(body: child),
      ),
    );
  }

  const dark = Brightness.dark;
  const ltr = TextDirection.ltr;
  for (final (look, size, scale, brightness, direction, locale) in [
    ('states', const Size(360, 1380), 1.0, dark, ltr, 'en'),
    ('states_light', const Size(360, 1380), 1.0, Brightness.light, ltr, 'en'),
    ('states_large_text', const Size(320, 3270), 2.0, dark, ltr, 'de'),
    (
      'states_right_to_left',
      const Size(360, 1380),
      1.0,
      dark,
      TextDirection.rtl,
      'en',
    ),
  ]) {
    testWidgets(look, (tester) async {
      final panes = PaneController(vsync: tester);
      addTearDown(panes.dispose);
      await show(
        tester,
        size,
        PaneScope(
          controller: panes,
          listDocked: false,
          sideDocked: false,
          child: Column(
            children: [
              for (final (state, keys, isRefused) in [
                for (final state in encryptionStates.values)
                  (state, KeysStatus.ready, false),
                (const EncryptionStateNone(), KeysStatus.lost, false),
                (const EncryptionStateNone(), KeysStatus.ready, true),
              ]) ...[
                ChatHeader(
                  target: sampleTarget('iris', online: true),
                  id: 'iris',
                  phase: ConnectionPhase.registered,
                  onTap: () {},
                  onSearch: () {},
                  lock: EncryptionLock(
                    state,
                    keys: keys,
                    nick: 'iris',
                    onPressed: () {},
                  ),
                ),
                EncryptionStrip(
                  state,
                  keys: keys,
                  nick: 'iris',
                  theirNumber: theirNumber,
                  send: (_) {},
                  onVerify: () {},
                  onTryAgain: isRefused ? () {} : null,
                  onGiveUp: () {},
                ),
              ],
            ],
          ),
        ),
        scale: scale,
        brightness: brightness,
        locale: Locale(locale),
        direction: direction,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$look.png'),
      );
    });
  }

  for (final (look, state, size, scale, brightness) in [
    ('none_phone', 'none', const Size(360, 640), 1.0, dark),
    ('unverified_phone', 'unverified', const Size(360, 640), 1.0, dark),
    ('changed_phone', 'changed', const Size(360, 800), 1.0, Brightness.light),
    ('changed_large_text', 'changed', const Size(320, 700), 2.0, dark),
    ('changed_landscape', 'changed', const Size(800, 360), 1.0, dark),
    ('verified_tablet', 'verified', const Size(1000, 700), 1.0, dark),
  ]) {
    testWidgets('sheet $look', (tester) async {
      await show(
        tester,
        size,
        const SizedBox.expand(),
        scale: scale,
        brightness: brightness,
      );
      showObbySheet<void>(
        tester.element(find.byType(SizedBox).first),
        child: EncryptionDetails(
          encryptionStates[state]!,
          keys: KeysStatus.ready,
          nick: 'iris',
          theirNumber: theirNumber,
          ourNumber: ourNumber,
          send: (_) {},
        ),
      ).ignore();
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/sheet_$look.png'),
      );
    });
  }
}
