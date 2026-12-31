import 'dart:async';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/chat/notices_view.dart';
import 'package:obby_mobile/features/chat/server_notice.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  NoticesRow row(WidgetTester tester) =>
      tester.widget(find.byType(NoticesRow, skipOffstage: false));

  Finder notice(String text) => find.descendant(
    of: find.byType(NoticeRow),
    matching: find.textContaining(text, findRichText: true),
  );

  /// As on a bad line, the server goes on long after its first words.
  bool slowlyGreet(ScriptedClient client, String line, String welcome) {
    if (line.startsWith('USER ')) {
      client.say(':irc.test 001 maya :Welcome');
      Timer(const Duration(milliseconds: 500), () {
        client
          ..say(':irc.test 251 maya :There are 3 users')
          ..say(':irc.test 375 maya :- irc.test Message of the day -')
          ..say(':irc.test 372 maya :- $welcome')
          ..say(':irc.test 372 maya :- Be kind')
          ..say(':irc.test 376 maya :End');
      });
      return true;
    }
    return line.startsWith('WHO ');
  }

  testWidgets('what the server says to us alone is in its notices', (
    tester,
  ) async {
    final server = await ScriptedServer.start(
      answer: (client, line) =>
          slowlyGreet(client, line, 'Welcome to Fernwood'),
    );
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.pump(const Duration(seconds: 1));
    final client = server.clients.last
      ..say(':irc.test NOTICE maya :Restart at noon')
      ..say(':irc.test NOTICE maya :It takes a minute');
    await tester.until(() => row(tester).isNew);
    expect(row(tester).hasAlerts, isFalse, reason: 'nobody asked');

    client.say(':irc.test 482 maya #tea :You are no operator');
    await tester.until(() => row(tester).hasAlerts);

    await tester.tap(find.byType(NoticesRow));
    await tester.until(
      () => notice('Restart at noon').hitTestable().evaluate().isNotEmpty,
    );
    expect(find.byType(ChatHeader), findsOneWidget);
    expect(notice('Restart at noon\nIt takes a minute'), findsOneWidget);
    expect(notice('#tea: You are no operator'), findsOneWidget);
    expect(notice('Welcome to Fernwood\nBe kind'), findsOneWidget);
    expect(notice('3 users'), findsNothing);
    await tester.until(() => !row(tester).hasAlerts && !row(tester).isNew);

    client.say(':irc.test NOTICE maya :Noon it is');
    await tester.until(() => notice('Noon it is').evaluate().isNotEmpty);
    expect(row(tester).isNew, isFalse, reason: 'the reader sees it');
    await tester.leave();
  });

  testWidgets('the message of the day stays away when it is turned off', (
    tester,
  ) async {
    final server = await ScriptedServer.start(
      answer: (client, line) =>
          slowlyGreet(client, line, 'Welcome to Fernwood'),
    );
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) => values.of(Setting.showMotd).value = false,
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last.say(':irc.test NOTICE maya :Restart at noon');
    await tester.tap(find.byType(NoticesRow));
    await tester.until(() => notice('Restart at noon').evaluate().isNotEmpty);
    expect(notice('Fernwood'), findsNothing);
    await tester.leave();
  });

  testWidgets('a command that has no screen shows its answer', (tester) async {
    final server = await ScriptedServer.start(
      answer: (client, line) {
        if (line.startsWith('WHO ')) return true;
        if (line != 'info') return false;
        client
          ..say(':irc.test 371 maya :|  Made by hand  |')
          ..say(':irc.test 371 maya :|  in Fernwood   |')
          ..say(':irc.test 374 maya :End of INFO');
        return true;
      },
    );
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = '#tea',
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    final session = tester
        .state<ObbyAppState>(find.byType(ObbyApp))
        .startup!
        .connections!['one']!;
    await session.untilRegistered();
    server.clients.last
      ..say(':irc.test 770 maya :display-name')
      ..say(':irc.test 799 maya :Nobody asked');
    await tester.until(() => row(tester).isNew);
    // What comes within a second is one text.
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.text('Show answer'), findsNothing);
    await tester.enterText(find.byType(TextField), '/info');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Send message'));
    await tester.until(
      () => find.text('Show answer').hitTestable().evaluate().isNotEmpty,
    );
    expect(find.text('|  Made by hand  |'), findsOneWidget);
    await tester.tap(find.text('Show answer'));
    await tester.until(
      () =>
          notice('|  Made by hand  |\n|  in Fernwood   |')
              .evaluate()
              .isNotEmpty,
    );
    expect(notice('End of'), findsNothing);
    await tester.leave();
  });

  testWidgets('a server without a message of the day says so when asked', (
    tester,
  ) async {
    final server = await ScriptedServer.start(
      answer: (client, line) {
        if (line != 'motd') return false;
        client.say(':irc.test 422 maya :MOTD File is missing');
        return true;
      },
    );
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = '#tea',
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.enterText(find.byType(TextField), '/motd');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Send message'));
    await tester.untilShown('This server has no message of the day');
    await tester.until(() => !row(tester).hasAlerts);
    await tester.leave();
  });

  test('a message of the day without end stops growing', () {
    var notice = ServerNotice(id: 1, time: DateTime(2026), text: '');
    for (var line = 0; line < 1000; line++) {
      notice = notice.withLine('x' * 400);
    }
    expect(notice.text.length, lessThan(ServerNotice.mostCharacters + 500));
  });
}
