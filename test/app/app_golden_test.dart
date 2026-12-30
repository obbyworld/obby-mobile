@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/startup.dart';

import '../engine/engine_fixture.dart';
import 'golden_app.dart';

void main() {
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  setUpAll(loadFonts);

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
