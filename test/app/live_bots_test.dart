import 'dart:convert';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';
import 'package:obby_mobile/features/chat/composer/bot_form.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  for (final (name, size) in [
    ('phone', const Size(360, 800)),
    ('tablet', const Size(1280, 900)),
  ]) {
    testWidgets('a bot in the list leads to its commands, on a $name', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final server = await ScriptedServer.start(
        offers: 'message-tags batch obby.world/channel-bots',
      );
      await tester.open(
        await phoneOn(
          server.port,
          channels: ['#tea'],
          change: (values) =>
              values.of(Setting.openChat, server: 'one').value = '#tea',
        ),
      );
      await tester.until(() => hasJoined(server, '#tea'));
      Map<String, Object> command(String name, List<String> contexts) => {
        'name': name,
        'description': 'What $name does',
        'contexts': contexts,
        'options': [
          {'name': 'city', 'type': 'string', 'required': true},
        ],
      };
      final info = base64.encode(
        utf8.encode(
          jsonEncode({
            'event': 'add',
            'bot_id': 'pb1',
            'nick': 'bob',
            'scope': 'server',
            'status': 'active',
            'commands': [
              command('weather', ['public']),
              command('forecast', ['pm']),
            ],
          }),
        ),
      );
      server.clients.last.say(
        '@obby.world/bot-info=$info :irc.test TAGMSG maya',
      );
      final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
      final session = startup.connections!['one']!;
      // The menu offers what is known when it opens.
      await tester.until(() => session.state.value.bots.isNotEmpty);

      final menu = find.byType(NetworkHeader).hitTestable();
      if (menu.evaluate().isEmpty) await tester.binding.handlePopRoute();
      await tester.until(() => menu.evaluate().isNotEmpty);
      await tester.tap(menu);
      await tester.tapText('Bots');
      await tester.tapText('bob');
      final weather = find.widgetWithText(ListTile, '/weather <city>');
      await tester.until(
        () =>
            weather.evaluate().isNotEmpty &&
            tester.widget<ListTile>(weather).onTap != null,
      );
      expect(find.text('What weather does'), findsOneWidget);
      await tester.tapText('/weather <city>');
      await tester.until(() => find.byType(BotForm).evaluate().isNotEmpty);
      await tester.leave();
    });
  }
}
