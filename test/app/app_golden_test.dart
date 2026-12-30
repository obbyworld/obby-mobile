@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';

import '../engine/engine_fixture.dart';
import 'saved_app.dart';

Future<void> _loadFont(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.syncValue(ByteData.sublistView(bytes)));
  await loader.load();
}

void main() {
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  setUpAll(() async {
    await _loadFont('Recursive', 'assets/fonts/Recursive.ttf');
    final flutter = Platform.environment['FLUTTER_ROOT']!;
    await _loadFont(
      'MaterialIcons',
      '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  });

  Future<AppFolders> phone(
    WidgetTester tester, {
    String server = 'one',
    String chat = '',
  }) async {
    final folders = newFolders();
    await tester.runAsync(
      () => saveValues(folders, (values) {
        const channels = ['#general', '#design', '#releases', '#off-topic'];
        saveServer(values, 'one', name: 'Fernwood', channels: channels);
        saveServer(values, 'two', name: 'Dunes');
        saveServer(values, 'three', name: 'Harbor');
        values.of(Setting.openServer).value = server;
        if (server.isEmpty) return;
        values.of(Setting.openChat, server: server).value = chat;
        values.of(Setting.channelTree, server: server).value = const OrderTree()
            .including(channels)
            .toJson();
      }),
    );
    return folders;
  }

  Future<void> compare(
    WidgetTester tester,
    AppFolders folders,
    String name, {
    Size size = const Size(360, 800),
    Brightness brightness = Brightness.dark,
    double textScale = 1,
    Locale locale = const Locale('en'),
    Future<void> Function()? before,
  }) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = size * 2;
    tester.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = textScale
      ..localesTestValue = [locale];
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(ObbyApp(folders));
    await before?.call();
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets('a phone, ${brightness.name}', (tester) async {
      await compare(
        tester,
        await phone(tester),
        'phone_${brightness.name}',
        brightness: brightness,
      );
    });

    testWidgets('a tablet, ${brightness.name}', (tester) async {
      await compare(
        tester,
        await phone(tester),
        'tablet_${brightness.name}',
        size: const Size(1180, 820),
        brightness: brightness,
      );
    });
  }

  testWidgets('a phone on its side', (tester) async {
    await compare(
      tester,
      await phone(tester, chat: '#design'),
      'landscape',
      size: const Size(800, 360),
    );
  });

  testWidgets('an open chat', (tester) async {
    await compare(tester, await phone(tester, chat: '#design'), 'chat');
  });

  testWidgets('Home', (tester) async {
    await compare(tester, await phone(tester, server: ''), 'home');
  });

  testWidgets('files that do not open, with 200 % text', (tester) async {
    final folders = await phone(tester);
    File(folders.noBackup.path).writeAsStringSync('');
    await compare(
      tester,
      folders,
      'start_failed_large_text',
      size: const Size(320, 800),
      textScale: 2,
      before: () async {
        final app = tester.state<ObbyAppState>(find.byType(ObbyApp));
        for (var i = 0; i < 200 && app.startup!.problem == null; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(app.startup!.problem, StartProblem.failed);
      },
    );
  });

  testWidgets('settings that cannot be read', (tester) async {
    final folders = await phone(tester);
    Process.runSync('chmod', ['000', folders.values.path]);
    await compare(tester, folders, 'settings_unreadable');
  });
}
