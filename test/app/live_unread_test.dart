import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/ui/timeline/timeline.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Finder said(String text) =>
      find.textContaining(text, findRichText: true).hitTestable();

  Object? lineIn(WidgetTester tester) => tester
      .widgetList<Timeline>(find.byWidgetPredicate((it) => it is Timeline))
      .firstOrNull
      ?.unreadId;

  void openTea(ValueStore values) =>
      values.of(Setting.openChat, server: 'one').value = '#tea';

  /// Keeps our read position in #tea, as another device left it. We never read
  /// #tea when there is none.
  Future<ScriptedServer> serverWith(
    HistoryServer tea, {
    required int? read,
    Duration thinks = Duration.zero,
  }) => ScriptedServer.start(
    offers: '${HistoryServer.offers} draft/read-marker',
    answer: (client, line) {
      if (line.contains('JOIN')) {
        client
          ..say(':irc.test 005 maya CHATHISTORY=${tea.atMost} :are supported')
          ..say(':irc.test 900 maya maya!u@h maya :You are now logged in')
          ..say(':maya!u@h JOIN #tea')
          ..say(
            ':irc.test MARKREAD #tea '
            '${read == null ? '*' : 'timestamp=${HistoryServer.timeOf(read)}'}',
          );
        return true;
      }
      if (line.contains('MARKREAD')) return true;
      if (thinks > Duration.zero && line.contains('CHATHISTORY LATEST')) {
        Timer(thinks, () => tea.answer(client, line));
        return true;
      }
      return tea.answer(client, line);
    },
  );

  List<String> marksOf(ScriptedServer server) => [
    for (final line in server.clients.last.heard)
      if (line.contains('MARKREAD')) line.split('timestamp=').last,
  ];

  testWidgets('a chat opens at what is new, and is read at its end', (
    tester,
  ) async {
    final tea = HistoryServer()..add(100);
    final server = await serverWith(tea, read: 98);
    final folders = await phoneOn(server.port, change: openTea);
    await tester.open(folders);
    await tester.until(() => said('line 100').evaluate().isNotEmpty);
    await tester.until(() => lineIn(tester) != null);
    await tester.until(() => marksOf(server).isNotEmpty);
    expect(marksOf(server), [HistoryServer.timeOf(100)]);
    await tester.until(() => lineIn(tester) == null);
    await tester.leave();

    // Much is said while the app is closed.
    tea.add(60);
    await tester.open(folders);
    await tester.until(() => said('line 101').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(said('line 101'), findsOneWidget);
    expect(said('line 160'), findsNothing);
    expect(marksOf(server), isEmpty);
    await tester.tap(find.byTooltip('Scroll to bottom'));
    await tester.until(() => marksOf(server).isNotEmpty);
    expect(marksOf(server), [HistoryServer.timeOf(160)]);
    await tester.leave();
  });

  testWidgets('what is new waits for the reader, however late it comes', (
    tester,
  ) async {
    final tea = HistoryServer()..add(100);
    final server = await serverWith(
      tea,
      read: 100,
      thinks: const Duration(seconds: 1),
    );
    final folders = await phoneOn(server.port, change: openTea);
    await tester.open(folders);
    await tester.until(() => said('line 100').evaluate().isNotEmpty);
    await tester.leave();

    tea.add(60);
    await tester.open(folders);
    await tester.until(() => said('line 101').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(said('line 101'), findsOneWidget);
    expect(marksOf(server), isEmpty);
    await tester.leave();
  });

  testWidgets('the reader starts at the oldest of what is new, when that comes '
      'last', (tester) async {
    final tea = HistoryServer()
      ..add(105)
      ..atMost = 50;
    final server = await serverWith(tea, read: 105);
    final folders = await phoneOn(server.port, change: openTea);
    await tester.open(folders);
    await tester.until(() => said('line 105').evaluate().isNotEmpty);
    await tester.leave();

    tea.add(60);
    await tester.open(folders);
    await tester.until(() => said('line 106').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(said('line 106'), findsOneWidget);
    expect(said('line 165'), findsNothing);
    expect(marksOf(server), isEmpty);
    await tester.leave();
  });

  testWidgets('another device reads the chat', (tester) async {
    final tea = HistoryServer()..add(160);
    final server = await serverWith(tea, read: 98);
    final folders = await phoneOn(server.port, change: openTea);
    await tester.open(folders);
    await tester.until(() => lineIn(tester) != null);
    await tester.until(() => said('line 99').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    final top = tester.getTopLeft(said('line 105'));
    void readElsewhere(int number) => server.clients.last.say(
      ':irc.test MARKREAD #tea timestamp=${HistoryServer.timeOf(number)}',
    );

    final before = lineIn(tester);
    readElsewhere(120);
    await tester.until(() => lineIn(tester) != before);
    expect(lineIn(tester), isNotNull);
    readElsewhere(160);
    await tester.until(() => lineIn(tester) == null);
    expect(tester.getTopLeft(said('line 105')), top);
    expect(marksOf(server), isEmpty);
    await tester.leave();
  });

  testWidgets('what comes while nobody looks stays new', (tester) async {
    final tea = HistoryServer()..add(100);
    final server = await serverWith(tea, read: 100);
    final folders = await phoneOn(server.port, change: openTea);
    await tester.open(folders);
    await tester.until(() => said('line 100').evaluate().isNotEmpty);
    void turn(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    turn(.inactive);
    for (var i = 0; i < 40; i++) {
      tea.saySomething(server.clients.last);
    }
    await tester.until(() => lineIn(tester) != null);
    await tester.until(() => said('line 101').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    turn(.resumed);
    await tester.pump(const Duration(seconds: 2));
    expect(said('line 101'), findsOneWidget);
    expect(find.text('40'), findsWidgets, reason: 'they are still unread');
    await tester.tap(find.byTooltip('Scroll to bottom'));
    await tester.until(() => find.text('40').evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('the line stays in its place and ends while people talk', (
    tester,
  ) async {
    final tea = HistoryServer()..add(100);
    final server = await serverWith(tea, read: 98);
    await tester.open(await phoneOn(server.port, change: openTea));
    await tester.until(() => lineIn(tester) != null);
    final lines = <Object?>{};
    for (var i = 0; i < 40; i++) {
      tea.saySomething(server.clients.last);
      await tester.pump(const Duration(milliseconds: 250));
      lines.add(lineIn(tester));
    }
    expect(lines, hasLength(2), reason: 'the first line, then none');
    expect(lines.last, isNull);
    await tester.leave();
  });

  testWidgets('a channel we never read starts at its end', (tester) async {
    final server = await serverWith(HistoryServer()..add(100), read: null);
    await tester.open(await phoneOn(server.port, change: openTea));
    await tester.until(() {
      expect(lineIn(tester), isNull);
      return said('line 100').evaluate().isNotEmpty &&
          marksOf(server).isNotEmpty;
    });
    // The server hears when we came, and nothing after that.
    await tester.pump(const Duration(seconds: 2));
    expect(marksOf(server), hasLength(1));
    await tester.leave();
  });
}
