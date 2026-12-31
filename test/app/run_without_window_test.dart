import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/main.dart' as app;

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';
import 'notification_shade.dart';

/// The channels of ours that Android answers before there is an activity.
Set<String> _answeredWithoutWindow() => {
  for (final file in Directory(
    'android/app/src/main/kotlin/world/obby/mobile',
  ).listSync().whereType<File>())
    if (!file.path.endsWith('MainActivity.kt'))
      for (final channel in RegExp(
        '"(world.obby.mobile/[a-z_]+)"',
      ).allMatches(file.readAsStringSync()))
        channel[1]!,
};

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a run without a window asks nothing that only a window answers',
    (tester) async {
      FlutterSecureStoragePlatform.instance = LockableKeyStore();
      final shade = NotificationShade(tester);
      final history = HistoryServer();
      final server = await ScriptedServer.start(
        offers: HistoryServer.offers,
        answer: (client, line) {
          if (line.split(' ') case [final label, 'WHOIS', final nick]) {
            client.say('$label :irc.test 318 $nick $nick :End');
            return true;
          }
          return history.answer(client, line);
        },
      );
      final AppFolders(:settings) = await phoneOn(
        server.port,
        change: (values) => values.of(Setting.showNotifications).value = true,
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      const folders = MethodChannel('plugins.flutter.io/path_provider');
      const network = MethodChannel(
        'dev.fluttercommunity.plus/connectivity_status',
      );
      messenger
        ..setMockMethodCallHandler(folders, (_) async => settings.path)
        ..setMockMethodCallHandler(network, (_) async => null);
      final asked = <String>{};
      messenger.allMessagesHandler = (channel, handler, message) {
        asked.add(channel);
        return handler?.call(message);
      };
      addTearDown(() {
        messenger
          ..allMessagesHandler = null
          ..setMockMethodCallHandler(folders, null)
          ..setMockMethodCallHandler(network, null);
        HttpOverrides.global = null;
      });

      await app.main(['no-window']);
      await tester.pump();
      final isDone = shade.press(
        '["one","bob"]',
        about: '["one","bob",1,false,null]',
        answer: 'on my way',
      );
      expect(await isDone, isTrue);
      expect(server.clients.single.heard.last, startsWith('QUIT'));

      final ours = asked.where((it) => it.startsWith('world.obby.mobile/'));
      expect(ours, contains('world.obby.mobile/notifications'));
      expect(ours.toSet().difference(_answeredWithoutWindow()), isEmpty);
    },
  );
}
