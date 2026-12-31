import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/chat_view.dart';
import 'package:obby_mobile/features/chat/search/search_pane.dart';
import 'package:obby_mobile/features/chat/search/search_result.dart';
import 'package:obby_mobile/features/members/person_profile.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Finder found(String text) => find.descendant(
    of: find.byType(SearchResult),
    matching: find.textContaining(text, findRichText: true),
  );
  Finder said(String text) => find
      .descendant(
        of: find.byType(ChatView),
        matching: find.textContaining(text, findRichText: true),
      )
      .hitTestable();

  Future<void> search(WidgetTester tester, String words) async {
    await tester.until(
      () =>
          find.byTooltip('Search messages').hitTestable().evaluate().isNotEmpty,
    );
    await tester.tap(find.byTooltip('Search messages'));
    await tester.until(
      () => find.byType(SearchPane).hitTestable().evaluate().isNotEmpty,
    );
    await tester.enterText(
      find.descendant(
        of: find.byType(SearchPane),
        matching: find.byType(TextField),
      ),
      words,
    );
  }

  Future<(ScriptedServer, HistoryServer)> open(
    WidgetTester tester, {
    String offers = HistoryServer.offers,
  }) async {
    final tea = HistoryServer()..add(400);
    final server = await ScriptedServer.start(
      offers: offers,
      answer: tea.answer,
    );
    await tester.open(
      await phoneOn(
        server.port,
        channels: ['#tea', '#coffee'],
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = '#tea',
      ),
    );
    await tester.until(() => hasJoined(server, '#coffee'));
    return (server, tea);
  }

  testWidgets('a result leads to its message, and the results stay', (
    tester,
  ) async {
    await open(tester);
    await tester.until(() => said('line 400').evaluate().isNotEmpty);
    await search(tester, 'line 361');
    await tester.until(() => found('line 361').evaluate().isNotEmpty);
    expect(find.byType(SearchResult), findsOneWidget);
    await tester.tap(found('line 361'));
    await tester.until(() => said('line 361').evaluate().isNotEmpty);

    await tester.tap(find.byTooltip('Search messages'));
    await tester.until(
      () => found('line 361').hitTestable().evaluate().isNotEmpty,
    );
    await tester.leave();
  });

  testWidgets('the server is asked for what we do not have', (tester) async {
    final (_, tea) = await open(tester);
    await tester.until(() => said('line 400').evaluate().isNotEmpty);
    await search(tester, 'line 120');
    await tester.untilShown('No messages match');
    final asked = tea.asked.length;
    await tester.tapText('Search older messages on the server');
    await tester.until(() => found('line 120').evaluate().isNotEmpty);
    expect(tea.asked.length, greaterThan(asked + 1));
    await tester.tapText('Stop searching');
    await tester.tap(found('line 120'));
    await tester.until(() => said('line 120').evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('another chat opens at the message', (tester) async {
    final (server, _) = await open(tester, offers: 'message-tags server-time');
    for (var i = 1; i <= 60; i++) {
      server.clients.last.say(':iris!u@h PRIVMSG #coffee :bean $i');
    }
    await search(tester, 'bean 7');
    await tester.untilShown('No messages match');
    expect(find.text('Search older messages on the server'), findsNothing);
    await tester.tapText('Search more chats');
    await tester.until(() => found('bean 7').evaluate().isNotEmpty);
    await tester.tap(found('bean 7'));
    await tester.until(() => said('bean 7').evaluate().isNotEmpty);
    expect(
      find.descendant(
        of: find.byType(ChatHeader),
        matching: find.textContaining('coffee'),
      ),
      findsOneWidget,
    );
    await tester.leave();
  });

  Future<ScriptedServer> openWide(WidgetTester tester) async {
    const size = Size(1280, 800);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final (server, _) = await open(tester);
    await tester.until(() => said('line 400').evaluate().isNotEmpty);
    await search(tester, 'line 34');
    await tester.until(() => found('line 349').evaluate().isNotEmpty);
    return server;
  }

  bool isShown(Finder finder) => finder.hitTestable().evaluate().isNotEmpty;

  testWidgets('a wide window finds nothing that was deleted', (tester) async {
    await openWide(tester);
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    await tester.runAsync(startup.connections!.clearHistory);
    await tester.until(() => !isShown(find.byType(SearchResult)));
    expect(find.text('line 34'), findsOneWidget);
    await tester.leave();
  });

  testWidgets('a wide window shows the results beside the chat', (
    tester,
  ) async {
    final server = await openWide(tester);
    server.clients.last.say(':ada!u@h PRIVMSG #tea :who is it?');
    final author = find.descendant(
      of: find.byType(ChatView),
      matching: find.text('ada'),
    );
    await tester.until(() => isShown(author));
    await tester.tap(author);
    await tester.until(() => isShown(find.byType(PersonProfile)));
    await tester.tap(find.byType(CloseButton).hitTestable());
    await tester.until(() => isShown(found('line 349')));

    await tester.tap(found('line 346'));
    await tester.until(() => said('line 346').evaluate().isNotEmpty);
    expect(found('line 349').hitTestable(), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.until(() => find.byType(SearchPane).evaluate().isEmpty);
    expect(said('line 346'), findsOneWidget);
    await tester.leave();
  });
}
