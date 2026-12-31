@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/settings/settings_page.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

import '../engine/fake_push.dart';
import 'golden_app.dart';
import 'notification_shade.dart';
import 'saved_app.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> openSettings(WidgetTester tester, [IconData? group]) async {
    await tester.pump(const Duration(milliseconds: 600));
    await tap(tester, find.text('maya'));
    await tap(tester, find.byIcon(Icons.settings_outlined));
    if (group == null) return;
    await tester.dragUntilVisible(
      find.byIcon(group),
      find.byType(ListView).first,
      const Offset(0, -100),
    );
    await tap(tester, find.byIcon(group));
  }

  for (final (name, size, brightness, textScale, locale) in [
    ('phone', const Size(360, 800), Brightness.dark, 1.0, 'en'),
    ('landscape', const Size(800, 360), Brightness.dark, 1.0, 'en'),
    ('tablet', const Size(1180, 820), Brightness.light, 1.0, 'en'),
    ('large_text', const Size(320, 800), Brightness.light, 2.0, 'de'),
  ]) {
    Future<void> show(
      WidgetTester tester,
      String page,
      Future<void> Function() before,
    ) async => await compare(
      tester,
      await phone(tester),
      'settings_${page}_$name',
      size: size,
      brightness: brightness,
      textScale: textScale,
      locale: Locale(locale),
      before: before,
    );

    testWidgets('groups, $name', (tester) async {
      await show(tester, 'groups', () => openSettings(tester));
    });

    testWidgets('chat, $name', (tester) async {
      await show(
        tester,
        'chat',
        () => openSettings(tester, Icons.chat_bubble_outline_rounded),
      );
    });

    testWidgets('privacy, $name', (tester) async {
      await show(
        tester,
        'privacy',
        () => openSettings(tester, Icons.shield_outlined),
      );
    });

    testWidgets('notifications, $name', (tester) async {
      FakePush.install(carriers: ['org.ntfy']);
      NotificationShade(tester).names = {'org.ntfy': 'ntfy'};
      await show(tester, 'notifications', () async {
        await openSettings(tester, Icons.notifications_outlined);
        await tap(tester, find.byType(Switch).first);
      });
    });

    testWidgets('history, $name', (tester) async {
      await show(
        tester,
        'history',
        () => openSettings(tester, Icons.history_rounded),
      );
    });

    testWidgets('a choice, $name', (tester) async {
      await show(tester, 'choice', () async {
        await openSettings(tester, Icons.shield_outlined);
        await tap(tester, find.byIcon(Icons.expand_more_rounded));
      });
    });

    testWidgets('search, $name', (tester) async {
      await show(tester, 'search', () async {
        await openSettings(tester);
        await tester.enterText(find.byType(TextField).first, 'enter');
        await tester.pump();
      });
    });
  }

  testWidgets('right to left', (tester) async {
    FakePush.install();
    NotificationShade(tester);
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(800, 360) * 2
      ..padding = const FakeViewPadding(left: 80);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider.value(
        value: ValueStore.open(newFolders().values),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: obbyTheme(Brightness.light),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          builder: (_, page) =>
              Directionality(textDirection: TextDirection.rtl, child: page!),
          home: const SettingsPage(null),
        ),
      ),
    );
    await tap(tester, find.byIcon(Icons.notifications_outlined));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/settings_right_to_left.png'),
    );
  });
}
