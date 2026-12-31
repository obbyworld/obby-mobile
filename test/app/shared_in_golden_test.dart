@Tags(['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../engine/engine_fixture.dart';
import 'golden_app.dart';
import 'saved_app.dart';

void main() {
  setUpAll(loadFonts);
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  for (final (name, size, brightness, textScale) in [
    ('dark', const Size(360, 800), Brightness.dark, 1.0),
    ('light', const Size(360, 800), Brightness.light, 1.0),
    ('landscape', const Size(800, 360), Brightness.dark, 1.0),
    ('copying', const Size(360, 800), Brightness.dark, 1.0),
    ('tablet', const Size(1180, 820), Brightness.light, 1.0),
    ('large_text', const Size(320, 640), Brightness.dark, 2.0),
  ]) {
    testWidgets('the chats that can get a file, $name', (tester) async {
      final folders = newFolders();
      await tester.runAsync(
        () => saveValues(folders, (values) {
          saveServer(
            values,
            'one',
            name: 'Fernwood',
            port: 1,
            isSecure: true,
            channels: ['#general', '#design', '#a-channel-with-a-long-name'],
          );
          saveServer(values, 'two', name: 'Dunes', port: 1, channels: ['#tea']);
          values.of(Setting.openServer).value = 'one';
          values.of(Setting.fileHosts, server: 'one').value = [
            'https://files.example.test',
          ];
        }),
      );
      await compare(
        tester,
        folders,
        'shared_$name',
        size: size,
        brightness: brightness,
        textScale: textScale,
        shared: Stream.value((
          text: '',
          files: name == 'copying'
              ? Completer<SharedFiles>().future
              : SynchronousFuture((
                  files: [
                    (file: File('${folders.settings.path}/a.png'), name: null),
                  ],
                  missing: name == 'light' ? .tooMuch : null,
                )),
        )),
        before: () async {
          while (find.text('Choose a chat').evaluate().isEmpty) {
            await tester.pump();
            await tester.runAsync(() => Future<void>.delayed(.zero));
          }
        },
      );
    });
  }
}
