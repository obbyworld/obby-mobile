import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/settings/setting.dart';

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

  testWidgets('an operator changes the topic', (tester) async {
    final server = await open(tester, rank: '@');
    await tester.until(() => inHeader('Week one').evaluate().isNotEmpty);
    await tester.tap(find.byType(ChatHeader));
    await tester.untilShown('Change topic');
    expect(find.textContaining('Set by \u2068iris\u2069'), findsOneWidget);
    await tester.tap(find.text('Change topic'));
    await tester.untilShown('Save');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField).last, 'Week\ntwo');
    await tester.tap(find.text('Save'));
    await tester.until(
      () => server.clients.last.heard.any((line) => line.startsWith('TOPIC')),
    );
    expect(server.clients.last.heard, contains('TOPIC #tea :Week two'));
    await tester.leave();
  });

  for (final (rank, modes, may) in [
    ('', '+nt', false),
    ('+', '+nt', false),
    ('', '+n', true),
  ]) {
    testWidgets('"$rank" in $modes ${may ? 'may' : 'may not'} change it', (
      tester,
    ) async {
      await open(tester, rank: rank, modes: modes);
      await tester.until(() => inHeader('Week one').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byType(ChatHeader));
      await tester.until(
        () => find.textContaining('Set by').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Change topic'), may ? findsOneWidget : findsNothing);
      await tester.leave();
    });
  }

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
