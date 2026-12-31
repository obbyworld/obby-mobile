import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/composer/composer.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Finder inHeader(String text) => find.descendant(
    of: find.byType(ChatHeader),
    matching: find.textContaining(text),
  );

  /// Opens [chat] on a server where we hold [rank] in #tea.
  Future<ScriptedServer> open(
    WidgetTester tester, {
    String chat = '#tea',
    String rank = '',
    String modes = '+nt',
  }) async {
    final server = await ScriptedServer.start(
      offers: 'message-tags server-time',
      answer: (client, line) {
        if (!line.startsWith('JOIN')) return false;
        client
          ..say(':maya!u@h JOIN #tea')
          ..say(':irc.test 332 maya #tea :Week \x02one\x02 https://a.example/x')
          ..say(':irc.test 333 maya #tea iris!u@h 1767225600')
          ..say(':irc.test 353 maya = #tea :${rank}maya iris theo')
          ..say(':irc.test 366 maya #tea :End')
          ..say(':irc.test 324 maya #tea $modes');
        return true;
      },
    );
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = chat,
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    return server;
  }

  testWidgets('a phone on its side keeps the text field above the keyboard', (
    tester,
  ) async {
    await open(tester);
    await tester.until(() => find.byType(TextField).evaluate().isNotEmpty);
    await tester.enterText(find.byType(TextField), 'Yes, this morning');
    await tester.binding.setSurfaceSize(const Size(914, 411));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(914, 411)
      ..padding = const FakeViewPadding(top: 24)
      ..viewPadding = const FakeViewPadding(top: 24)
      ..viewInsets = const FakeViewPadding(bottom: 255);
    addTearDown(tester.view.reset);
    await tester.until(() => find.byType(ChatHeader).evaluate().isEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Yes, this morning'), findsOneWidget);
    expect(
      tester.getRect(find.byType(Composer)).bottom,
      lessThanOrEqualTo(411 - 255),
    );
    expect(tester.getSize(find.byType(TextField)).height, greaterThan(40));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.until(() => find.byType(ChatHeader).evaluate().isNotEmpty);
    expect(find.text('Yes, this morning'), findsOneWidget);
    await tester.leave();
  });

  testWidgets('the header says who types and then the topic again', (
    tester,
  ) async {
    final server = await open(tester);
    await tester.until(() => inHeader('Week one').evaluate().isNotEmpty);
    final name = tester.getTopLeft(inHeader('tea').first);
    void type(String nick, String state) =>
        server.clients.last.say('@+typing=$state :$nick!u@h TAGMSG #tea');
    type('iris', 'active');
    await tester.until(() => inHeader('is typing').evaluate().isNotEmpty);
    expect(tester.getTopLeft(inHeader('tea').first), name);
    expect(
      find.bySemanticsLabel(RegExp('is typing, Week one')),
      findsOneWidget,
      reason: 'a screen reader still hears the topic',
    );
    type('theo', 'active');
    await tester.until(() => inHeader('are typing').evaluate().isNotEmpty);
    type('iris', 'done');
    type('theo', 'done');
    await tester.until(() => inHeader('Week one').evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('the header leads to the settings of the channel', (
    tester,
  ) async {
    final server = await open(tester, rank: '@');
    await tester.until(() => inHeader('Week one').evaluate().isNotEmpty);
    await tester.tap(find.byType(ChatHeader));
    await tester.untilShown('Channel settings');
    expect(find.textContaining('Set by \u2068iris\u2069'), findsOneWidget);
    await tester.tap(find.text('Channel settings'));
    await tester.untilShown('Protected topic');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.widgetWithText(TextField, 'Topic'), 'Week two');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.until(
      () => server.clients.last.heard.any((line) => line.startsWith('TOPIC')),
    );
    expect(server.clients.last.heard, contains('TOPIC #tea :Week two'));
    await tester.leave();
  });

  testWidgets('a private chat with a stranger has a name and a sheet', (
    tester,
  ) async {
    await open(tester, chat: 'nobody');
    expect(inHeader('nobody'), findsOneWidget);
    await tester.tap(find.byType(ChatHeader));
    await tester.untilShown('Copy nickname');
    await tester.leave();
  });
}
