import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/list_pane.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';
import 'package:obby_mobile/features/servers/server_form.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Startup startupOf(WidgetTester tester) =>
      tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;

  Future<void> openMenu(WidgetTester tester, String entry) async {
    await tester.until(() => startupOf(tester).connections != null);
    await tester.tap(find.byType(NetworkHeader));
    await tester.tapText(entry);
  }

  Future<void> edit(WidgetTester tester, String label, String text) async {
    await openMenu(tester, 'Edit connection');
    await tester.until(() => field(label).evaluate().isNotEmpty);
    await tester.enterText(field(label), text);
    await tester.tapText('Save');
  }

  Future<void> untilClosed(WidgetTester tester) =>
      tester.until(() => find.byType(ServerForm).evaluate().isEmpty);

  bool isShown(String text) => find.text(text).evaluate().isNotEmpty;

  testWidgets('another address takes the saved chats along, or leaves them', (
    tester,
  ) async {
    final one = await ScriptedServer.start();
    final two = await ScriptedServer.start();
    final three = await ScriptedServer.start();
    final folders = await phoneOn(
      one.port,
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = '#tea',
    );
    await tester.open(folders);
    await tester.until(() => hasJoined(one, '#tea'));
    one.clients.single.say(':bob!u@h PRIVMSG #tea :the kettle is on');
    Finder said() =>
        find.textContaining('the kettle is on', findRichText: true);
    await tester.until(() => said().evaluate().isNotEmpty);
    await tester.until(() => startupOf(tester).news.isNotEmpty);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 600));

    await edit(tester, 'Server Host', 'localhost:${two.port}');
    await tester.untilShown('Move your saved chats?');
    await tester.tapText('Leave');
    await untilClosed(tester);
    await tester.until(() => hasJoined(two, '#tea'));
    final startup = startupOf(tester);
    Future<bool> hasChats() =>
        hasHistory(networkOf(startup.values, 'one'), startup.history!);
    expect(
      await startup.history!.summaries((
        address: 'localhost:${one.port}',
        login: '',
        bouncerNetwork: '',
      )),
      isNotEmpty,
    );
    expect(await hasChats(), isFalse);

    await edit(tester, 'Server Host', 'localhost:${one.port}');
    await untilClosed(tester);
    await tester.until(() => one.clients.length == 2);
    expect(await hasChats(), isTrue);

    await edit(tester, 'Server Host', 'localhost:${three.port}');
    await tester.untilShown('Move your saved chats?');
    await tester.tapText('Move');
    await untilClosed(tester);
    await tester.until(() => three.clients.length == 1);
    expect(await hasChats(), isTrue);
    await tester.tap(
      find.descendant(of: find.byType(ListPane), matching: find.text('tea')),
    );
    await tester.until(() => said().evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('an address with other saved chats says so', (tester) async {
    final one = await ScriptedServer.start();
    final two = await ScriptedServer.start();
    final folders = await phoneOn(one.port);
    await tester.open(folders);
    Future<void> hear(ScriptedServer server) async {
      await tester.until(() => hasJoined(server, '#tea'));
      server.clients.last.say(':bob!u@h PRIVMSG #tea :hello');
      await tester.until(
        () => startupOf(tester).news.values.single.unread.value.isNotEmpty,
      );
    }

    await hear(one);
    await edit(tester, 'Port', '${two.port}');
    await tester.tapText('Leave');
    await untilClosed(tester);
    await hear(two);
    await edit(tester, 'Port', '${one.port}');
    await tester.untilShown('localhost:${one.port} already has saved chats');
    await tester.tapText('Cancel');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ServerForm), findsOneWidget);
    await tester.tapText('Save');
    await tester.tapText('Continue');
    await untilClosed(tester);
    await tester.until(() => one.clients.length == 2);
    await tester.leave();
  });

  testWidgets('two quick taps on Save ask once', (tester) async {
    final server = await ScriptedServer.start();
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    await tester.until(
      () => startupOf(tester).news.values.single.unread.value.isNotEmpty,
    );
    await openMenu(tester, 'Edit connection');
    await tester.until(() => field('Port').evaluate().isNotEmpty);
    await tester.enterText(field('Port'), '1');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ensureVisible(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.untilShown('Move your saved chats?');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Move your saved chats?'), findsOneWidget);
    await tester.tapText('Leave');
    await untilClosed(tester);
    await tester.leave();
  });

  testWidgets('the chats go along also after a login that never got through', (
    tester,
  ) async {
    final one = await ScriptedServer.start(offers: 'sasl=PLAIN');
    final two = await ScriptedServer.start();
    await tester.open(await phoneOn(one.port));
    await tester.until(() => hasJoined(one, '#tea'));
    one.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    final startup = startupOf(tester);
    await tester.until(
      () => startup.news.values.single.unread.value.isNotEmpty,
    );
    final session = startup.connections!['one']!;
    await one.stop();
    await tester.until(() => session.problem.value is Unreachable);
    session.logIn(account: 'maya', password: 'hunter2');
    await tester.pump(const Duration(seconds: 1));
    await tester.until(() => session.problem.value is Unreachable);

    await edit(tester, 'Port', '${two.port}');
    await tester.tapText('Move');
    await untilClosed(tester);
    await tester.until(() => hasJoined(two, '#tea'));
    expect(
      await hasHistory(networkOf(startup.values, 'one'), startup.history!),
      isTrue,
    );
    await tester.leave();
  });

  testWidgets('another name stays connected, another nick comes back', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    await edit(tester, 'Network Name', 'My tea house');
    await untilClosed(tester);
    await tester.until(() => isShown('My tea house'));
    expect(server.clients, hasLength(1));

    await edit(tester, 'Nickname', 'mia');
    await untilClosed(tester);
    await tester.until(() => server.clients.last.heard.contains('NICK mia'));
    await tester.leave();
  });

  testWidgets('a saved server password stays, changes or goes', (tester) async {
    final server = await ScriptedServer.start();
    final values = await tester.open(await phoneOn(server.port));
    values.of(Setting.allowsPlainText, server: 'one').value = false;
    String? password() => server.clients.last.heard
        .where((line) => line.startsWith('PASS'))
        .firstOrNull;
    await tester.until(() => hasJoined(server, '#tea'));

    await openMenu(tester, 'Edit connection');
    await tester.tapText('Use server password');
    await tester.enterText(field('Server password'), 'sesame');
    await tester.tapText('Save');
    await tester.tapText('Send unencrypted');
    await untilClosed(tester);
    await tester.until(
      () => server.clients.length == 2 && password() == 'PASS sesame',
    );

    await edit(tester, 'Real name', 'Maya Tea');
    await untilClosed(tester);
    await tester.until(
      () => server.clients.length == 3 && password() == 'PASS sesame',
    );

    await openMenu(tester, 'Edit connection');
    await tester.tapText('Use server password');
    await tester.tapText('Save');
    await untilClosed(tester);
    await tester.until(
      () =>
          server.clients.length == 4 &&
          server.clients.last.heard.contains('NICK maya'),
    );
    expect(password(), isNull);
    await tester.leave();
  });

  for (final deletes in [false, true]) {
    testWidgets(
      'a removed server ${deletes ? 'loses' : 'can keep'} its chats',
      (tester) async {
        final server = await ScriptedServer.start();
        final folders = await phoneOn(server.port);
        final values = await tester.open(folders);
        await tester.until(() => hasJoined(server, '#tea'));
        server.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
        final startup = startupOf(tester);
        final network = networkOf(values, 'one');
        final media = MediaCache(
          Directory('${folders.noBackup.path}/media'),
          mostBytes: 100,
        );
        final part = await media.newPart();
        await media.keep(part..writeAsStringSync('x'), (
          server: 'one',
          chat: null,
          address: 'a',
        ), .png);
        List<FileSystemEntity> pictures() => media.directory
            .listSync(recursive: true)
            .whereType<File>()
            .toList();
        expect(pictures(), hasLength(1));
        await tester.until(
          () => startup.news.values.single.unread.value.isNotEmpty,
        );
        await openMenu(tester, 'Remove server');
        await tester.untilShown('Remove localhost?');
        if (deletes) await tester.tapText('Delete its saved chat history too');
        await tester.tapText('Remove server', of: FilledButton);
        await tester.until(() => values.of(Setting.servers).value.isEmpty);
        await tester.until(
          () => find.text('Remove localhost?').evaluate().isEmpty,
        );
        expect(await hasHistory(network, startup.history!), !deletes);
        expect(values.servers, isEmpty);
        expect(pictures(), isEmpty);
        expect(startup.connections!.sessions.value, isEmpty);
        await tester.leave();
      },
    );
  }
}
