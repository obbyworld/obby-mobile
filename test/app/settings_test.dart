import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/phone_language.dart';
import 'package:obby_mobile/data/net/gate.dart' show MediaLevel;
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/settings/language_row.dart';
import 'package:obby_mobile/features/settings/setting_group.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

import '../engine/fake_push.dart';
import 'golden_app.dart';
import 'notification_shade.dart';
import 'saved_app.dart';

void main() {
  Future<ValueStore> openSettings(
    WidgetTester tester, {
    Size size = const Size(360, 800),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(offlineApp(await phone(tester)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('maya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ensureVisible(find.text('Settings'));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    return tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!.values;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// What is below the settings may wait for a server, so it never settles.
  Future<void> finishMoving(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await finishMoving(tester);
  }

  testWidgets('a phone shows one page after the other', (tester) async {
    await openSettings(tester);
    await tap(tester, 'Events');
    expect(find.text('Show Kicks'), findsOne);
    expect(find.text('Search settings'), findsNothing);

    await goBack(tester);
    expect(find.text('Search settings'), findsOne);
    expect(find.text('Show Kicks'), findsNothing);

    await goBack(tester);
    expect(find.text('Search settings'), findsNothing);
    expect(find.text('Fernwood'), findsOne);
  });

  testWidgets('a swipe from the edge goes back a page on iOS', (tester) async {
    await openSettings(tester);
    await tap(tester, 'Events');
    await tester.dragFrom(const Offset(5, 400), const Offset(300, 0));
    await finishMoving(tester);
    expect(find.text('Search settings'), findsOne);
    await tester.dragFrom(const Offset(5, 400), const Offset(300, 0));
    await finishMoving(tester);
    expect(find.text('Search settings'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final (name, size) in [
    ('tablet', const Size(1180, 820)),
    ('phone on its side', const Size(800, 360)),
  ]) {
    testWidgets('a $name shows the groups beside the page', (tester) async {
      await openSettings(tester, size: size);
      expect(find.text('Theme'), findsOne);
      await tap(tester, 'Events');
      expect(find.text('Settings'), findsOne);
      expect(find.text('Show All Events'), findsOne);
      await goBack(tester);
      expect(find.text('Settings'), findsNothing);
    });
  }

  testWidgets('a turned phone keeps the open page', (tester) async {
    await openSettings(tester);
    await tap(tester, 'Events');
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpAndSettle();
    expect(find.text('Show All Events'), findsOne);
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expect(find.text('Show All Events'), findsOne);
    await goBack(tester);
    expect(find.text('Search settings'), findsOne);
  });

  Future<void> turn(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  testWidgets('an answer counts when the phone turned meanwhile', (
    tester,
  ) async {
    final values = await openSettings(tester);
    await tap(tester, 'Appearance');
    await tap(tester, 'Theme');
    await turn(tester, const Size(800, 360));
    await tap(tester, 'Dark');
    expect(values.of(Setting.theme).value, ThemeMode.dark);
  });

  testWidgets('what is typed stays when the phone turns', (tester) async {
    await openSettings(tester);
    await tap(tester, 'Privacy');
    await tester.enterText(find.byType(TextField), 'eve@example.org');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    for (final size in const [Size(800, 360), Size(360, 800)]) {
      await turn(tester, size);
      await tester.ensureVisible(find.text('eve@example.org'));
      expect(find.textContaining('Enter a pattern like'), findsOne);
    }
  });

  testWidgets('asks before a word that was not added is lost', (tester) async {
    final values = await openSettings(tester);
    Future<void> type(String text) async {
      await tester.enterText(find.byType(TextField).last, text);
      await tester.pump();
    }

    await tap(tester, 'Privacy');
    await type('eve');
    await goBack(tester);
    await tap(tester, 'Cancel');
    expect(find.text('eve'), findsOne);
    await goBack(tester);
    await tap(tester, 'Discard');
    expect(find.text('Search settings'), findsOne);
    await tap(tester, 'Privacy');
    expect(find.text('eve'), findsNothing);
    expect(values.of(Setting.ignoreList).value, ['HistServ!*@*']);

    await turn(tester, const Size(800, 360));
    await type('eve');
    await tap(tester, 'Notifications');
    await type('tea');
    await tap(tester, 'Privacy');
    expect(find.text('eve'), findsOne);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await finishMoving(tester);
    expect(find.text('Search settings'), findsNothing);
  });

  testWidgets('every group has a row', (tester) async {
    await openSettings(tester, size: const Size(1180, 820));
    for (final group in SettingGroup.values) {
      await tester.tap(find.byIcon(group.icon));
      await tester.pumpAndSettle();
      expect(find.bySubtype<SettingRow>(), findsAny, reason: group.name);
    }
  });

  testWidgets('finds a setting by its name and by other words', (tester) async {
    final values = await openSettings(tester);
    Future<void> search(String words) async {
      await tester.enterText(find.byType(TextField).first, words);
      await tester.pumpAndSettle();
    }

    await search('youtube');
    expect(find.text('Media Previews'), findsOne);
    await search('BLOCK');
    expect(find.text('Ignore List'), findsOne);
    await search('dark mode');
    expect(find.text('Theme'), findsOne);
    await search('nothing like this');
    expect(find.text('No results. Try fewer letters'), findsOne);

    await search('kicks');
    await tap(tester, 'Show Kicks');
    expect(values.of(Setting.showKicks).value, isFalse);
  });

  testWidgets('a row waits for the one it needs', (tester) async {
    final values = await openSettings(tester);
    await tap(tester, 'Events');
    await tap(tester, 'Show All Events');
    expect(values.of(Setting.showEvents).value, isFalse);
    await tap(tester, 'Show Kicks');
    expect(values.of(Setting.showKicks).value, isTrue);
  });

  testWidgets('what is saved can shrink while nothing new is', (tester) async {
    final values = await openSettings(tester);
    await tap(tester, 'History');
    await tap(tester, 'Keep chat history on this device');
    expect(values.of(Setting.keepHistory).value, isFalse);
    await tap(tester, 'History disk limit');
    await tap(tester, '250 MB');
    expect(values.of(Setting.historyLimitMb).value, 250);
  });

  testWidgets('the theme shows at once', (tester) async {
    await openSettings(tester);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    Brightness shown() =>
        Theme.of(tester.element(find.text('Theme'))).brightness;
    await tap(tester, 'Appearance');
    expect(shown(), Brightness.light);
    await tap(tester, 'Theme');
    await tap(tester, 'Dark');
    expect(shown(), Brightness.dark);
    await tap(tester, 'Theme');
    await tap(tester, 'System default');
    expect(shown(), Brightness.light);
  });

  testWidgets('a choice explains what it can be', (tester) async {
    final values = await openSettings(tester);
    await tap(tester, 'Privacy');
    await tap(tester, 'Media Previews');
    expect(find.textContaining('unknown server'), findsOne);
    await tap(tester, 'Off');
    expect(values.of(Setting.mediaLevel).value, MediaLevel.off);
  });

  testWidgets('notifications turn on when the system allows them', (
    tester,
  ) async {
    final shade = NotificationShade(tester, allows: false);
    final values = await openSettings(tester);
    final isOn = values.of(Setting.showNotifications);
    expect(isOn.value, isFalse);
    await tap(tester, 'Notifications');
    await tap(tester, 'Show Notifications');
    expect(isOn.value, isFalse);
    expect(find.textContaining('in your system settings'), findsOne);
    shade.allows = true;
    await tap(tester, 'Show Notifications');
    expect(isOn.value, isTrue);

    // The reader takes the permission back in the system.
    bool shows() => tester
        .widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'Show Notifications'),
        )
        .value;
    expect(shows(), isTrue);
    shade.allows = false;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(shows(), isFalse);
    expect(isOn.value, isTrue);
    shade.allows = true;
    await tap(tester, 'Show Notifications');
    await tap(tester, 'Show Notifications');
    expect(isOn.value, isFalse);
    await tap(tester, 'Sound and Vibration');
    expect(shade.opened, ['Messages']);
  });

  testWidgets('the phone hears whether to stay connected', (tester) async {
    const channel = MethodChannel('world.obby.mobile/stay');
    final told = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        told.add([call.method, ?call.arguments].join(' '));
        return null;
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await openSettings(tester);
    expect(told, ['leave']);
    await tap(tester, 'Notifications');
    await tap(tester, 'Stay Connected');
    expect(told.skip(1), ['stay Stay Connected']);
    await tap(tester, 'Stay Connected');
    expect(told.skip(2), ['leave']);
  });

  testWidgets('only Android asks whether to stay connected', (tester) async {
    await openSettings(tester);
    await tap(tester, 'Notifications');
    expect(find.text('Enable Highlights'), findsOne);
    expect(find.text('Stay Connected'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the switch waits for what the system allows', (tester) async {
    final asked = Completer<void>();
    NotificationShade(tester).isAsked = asked.future;
    final values = await openSettings(tester);
    values.of(Setting.showNotifications).value = true;
    await tap(tester, 'Notifications');
    final row = find.widgetWithText(SwitchListTile, 'Show Notifications');
    expect(find.text('Show Notifications'), findsOne);
    expect(row, findsNothing);
    asked.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(row).value, isTrue);
  });

  testWidgets('the reader chooses who brings notifications', (tester) async {
    final push = FakePush.install(carriers: ['world.obby.mobile', 'org.ntfy']);
    NotificationShade(tester).names = {'org.ntfy': 'ntfy'};
    final values = await openSettings(tester);
    final carrier = values.of(Setting.pushCarrier);
    await tap(tester, 'Notifications');
    expect(
      find.textContaining('ntfy brings them while the app is closed'),
      findsOne,
    );
    expect(find.text('Notifications Source'), findsNothing);
    expect(carrier.value, isEmpty);
    expect(push.carrier, isNull);

    await tap(tester, 'Show Notifications');
    expect(carrier.value, 'org.ntfy');
    await tap(tester, 'Notifications Source');
    expect(find.textContaining('Google brings them'), findsOne);
    await tap(tester, 'Google');
    expect(carrier.value, 'world.obby.mobile');
    await tap(tester, 'Notifications Source');
    await tap(tester, 'None');
    expect(find.text('They come only while the app is open'), findsOne);
    await tap(tester, 'Stay Connected');
    expect(find.text('They come only while the app is open'), findsNothing);
    await tap(tester, 'Stay Connected');

    // The app that the reader chose can be gone.
    carrier.value = 'org.gone';
    await tester.pumpAndSettle();
    expect(find.text('They come only while the app is open'), findsOne);
  });

  testWidgets('a phone where nothing brings notifications says so', (
    tester,
  ) async {
    FakePush.install();
    NotificationShade(tester);
    await openSettings(tester);
    await tap(tester, 'Notifications');
    expect(find.textContaining('Install a UnifiedPush app'), findsOne);
    await tap(tester, 'Show Notifications');
    expect(find.text('Notifications Source'), findsNothing);
  });

  testWidgets('the system chooses the language', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      LanguageRow.channel,
      (call) async => calls.add(call.method),
    );
    await openSettings(tester);
    await tap(tester, 'Appearance');
    await tap(tester, 'Language');
    expect(calls, ['choose']);
  });

  for (final (what, error) in [
    ('that fails to open', PlatformException(code: 'error')),
    ('that nobody made', MissingPluginException()),
  ]) {
    testWidgets('a language page $what takes its row away', (tester) async {
      addTearDown(() => LanguageRow.isMissing.value = false);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        LanguageRow.channel,
        (_) => throw error,
      );
      await openSettings(tester);
      await tap(tester, 'Appearance');
      await tap(tester, 'Language');
      expect(find.text('Language'), findsNothing);
      expect(find.text('Theme'), findsOne);
    });
  }

  test('picks the language that is closest to the phone', () {
    Locale pick(Locale phone) => resolveLocale([phone], L10n.supportedLocales);
    const traditional = Locale('zh', 'TW');
    for (final (script, country, expected) in [
      ('Hant', 'HK', traditional),
      ('Hant', 'US', traditional),
      ('Hant', null, traditional),
      (null, 'TW', traditional),
      (null, 'HK', traditional),
      ('Hans', 'HK', const Locale('zh')),
      (null, 'CN', const Locale('zh')),
    ]) {
      final phone = Locale.fromSubtags(
        languageCode: 'zh',
        scriptCode: script,
        countryCode: country,
      );
      expect(pick(phone), expected, reason: '$phone');
    }
    expect(pick(const Locale('pt', 'BR')), const Locale('pt'));
    expect(pick(const Locale('hu')), const Locale('en'));
  });

  test('both systems offer every language of the app', () {
    final android = File('android/app/src/main/res/xml/locales_config.xml')
        .readAsStringSync();
    final ios = File('ios/Runner/Info.plist').readAsStringSync();
    for (final locale in L10n.supportedLocales) {
      final tag = switch (locale.toLanguageTag()) {
        'zh' => 'zh-Hans',
        'zh-TW' => 'zh-Hant',
        final tag => tag,
      };
      expect(android, contains('"$tag"'));
      expect(ios, contains('>$tag<'));
    }
  });

  testWidgets('hides a person by nick or by pattern', (tester) async {
    final values = await openSettings(tester);
    final list = values.of(Setting.ignoreList);
    await tap(tester, 'Privacy');
    Future<void> add(String pattern) async {
      await tester.enterText(find.byType(TextField), pattern);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await add('  eve ');
    expect(list.value.last, 'eve!*@*');
    await add('EVE');
    expect(find.text('Already in the list'), findsOne);
    await add('eve@example.org');
    expect(find.textContaining('Enter a pattern like'), findsOne);
    await add('*!troll@example.org');
    expect(list.value, ['HistServ!*@*', 'eve!*@*', '*!troll@example.org']);

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(list.value, ['eve!*@*', '*!troll@example.org']);
  });

  testWidgets('keeps what the reader types for others', (tester) async {
    final values = await openSettings(tester);
    await tap(tester, 'Status Messages');
    await tester.enterText(find.byType(TextField).last, ' off to bed ');
    expect(values.of(Setting.quitMessage).value, 'off to bed');
  });
}
