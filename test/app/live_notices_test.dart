import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('what the server says to us alone is in its notices', (
    tester,
  ) async {
    final server = await ScriptedServer.start(
      answer: (_, line) => line.startsWith('WHO '),
    );
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    final client = server.clients.last;
    void welcome(String line) => client
      ..say(':irc.test 375 maya :- irc.test Message of the day -')
      ..say(':irc.test 372 maya :- $line')
      ..say(':irc.test 372 maya :- Be kind')
      ..say(':irc.test 376 maya :End');
    welcome('Welcome to Fernwood');
    client.say(':irc.test NOTICE maya :Restart at noon');
    await tester.until(() => row(tester).isNew);
    expect(row(tester).hasAlerts, isFalse, reason: 'it refused CAP, not us');

    client.say(':irc.test 482 maya #tea :You are no operator');
    await tester.until(() => row(tester).hasAlerts);

    await tester.tap(find.byType(NoticesRow));
    await tester.until(
      () => notice('Restart at noon').hitTestable().evaluate().isNotEmpty,
    );
    expect(find.byType(ChatHeader), findsOneWidget);
    expect(notice('#tea: You are no operator'), findsOneWidget);
    expect(notice('Welcome to Fernwood\nBe kind'), findsOneWidget);
    await tester.until(() => !row(tester).hasAlerts && !row(tester).isNew);

    welcome('Welcome back');
    await tester.until(() => notice('Welcome back').evaluate().isNotEmpty);
    expect(notice('Welcome to Fernwood'), findsNothing);
    client.say(':irc.test NOTICE maya :Noon it is');
    await tester.until(() => notice('Noon it is').evaluate().isNotEmpty);
    expect(row(tester).isNew, isFalse, reason: 'the reader sees it');
    await tester.leave();
  });

  testWidgets('the message of the day stays away when it is turned off', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) => values.of(Setting.showMotd).value = false,
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last
      ..say(':irc.test 372 maya :- Welcome to Fernwood')
      ..say(':irc.test NOTICE maya :Restart at noon');
    await tester.tap(find.byType(NoticesRow));
    await tester.until(() => notice('Restart at noon').evaluate().isNotEmpty);
    expect(notice('Fernwood'), findsNothing);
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
