import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/servers/server_tile.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'saved_app.dart';

/// The whole app with its real engine and a server on a real socket, so the
/// clock runs as on a phone.
void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> until(WidgetTester tester, bool Function() isRight) async {
    final waited = Stopwatch()..start();
    while (!isRight()) {
      if (waited.elapsed > const Duration(seconds: 20)) {
        fail('never came: ${_texts(tester)}');
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> untilShown(WidgetTester tester, String text) =>
      until(tester, () => find.text(text).evaluate().isNotEmpty);

  Future<ValueStore> open(WidgetTester tester, AppFolders folders) async {
    await tester.pumpWidget(ObbyApp(folders));
    return tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!.values;
  }

  Future<void> leave(WidgetTester tester) async {
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    await until(tester, () => startup.connections != null);
    await startup.close();
    await startup.values.file.save();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  }

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Future<AppFolders> phoneOn(
    ScriptedServer server, {
    List<String> channels = const ['#tea'],
    void Function(ValueStore values)? change,
  }) async {
    final folders = newFolders();
    await saveValues(folders, (values) {
      saveServer(values, 'one', port: server.port, channels: channels);
      values.of(Setting.allowsPlainText, server: 'one').value = true;
      values.of(Setting.openServer).value = 'one';
      change?.call(values);
    });
    return folders;
  }

  testWidgets(
    'a mention lights up the channel and the server until it is read, '
    'also after a restart',
    (tester) async {
      final server = await ScriptedServer.start();
      final folders = await phoneOn(server);
      await open(tester, folders);
      await until(tester, () => _joined(server, '#tea'));
      server.clients.last.say(':bob!u@h PRIVMSG #tea :maya: hello');
      await until(tester, () => _mark(ChatRow, '1').evaluate().isNotEmpty);
      expect(
        _mark(ServerTile, '1'),
        findsNothing,
        reason: 'it is the open one',
      );
      await leave(tester);

      await open(tester, folders);
      await until(tester, () => _mark(ChatRow, '1').evaluate().isNotEmpty);
      await tester.longPress(find.text('tea'));
      await untilShown(tester, 'Mark as read');
      await tester.tap(find.text('Mark as read'));
      await until(tester, () => _mark(ChatRow, '1').evaluate().isEmpty);
      await leave(tester);
    },
  );

  testWidgets('a muted chat counts for itself and not for its server', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final folders = await phoneOn(
      server,
      change: (values) => values.of(Setting.openServer).value = '',
    );
    final values = await open(tester, folders);
    await until(tester, () => _joined(server, '#tea'));
    server.clients.last.say(':bob!u@h PRIVMSG #tea :maya: hello');
    await until(tester, () => _mark(ServerTile, '1').evaluate().isNotEmpty);
    values.of(Setting.muted, server: 'one', chat: '#tea').value = true;
    await until(tester, () => _mark(ServerTile, '1').evaluate().isEmpty);
    await leave(tester);
  });

  testWidgets('an invite can be dismissed, and joining answers the next one', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    await open(tester, await phoneOn(server));
    await until(tester, () => _joined(server, '#tea'));
    const invited = 'bob has invited you to join #secret';
    void invite(String nick) =>
        server.clients.last.say(':bob!u@h INVITE $nick #secret');
    invite('ada');
    invite('maya');
    await untilShown(tester, invited);
    expect(find.text(invited), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await until(tester, () => find.text(invited).evaluate().isEmpty);

    invite('maya');
    await untilShown(tester, invited);
    await tester.tap(find.text('Join'));
    await until(tester, () => _joined(server, '#secret'));
    await until(tester, () => find.text(invited).evaluate().isEmpty);
    await leave(tester);
  });

  testWidgets('a channel that we join opens, and leaving takes it away', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await open(tester, await phoneOn(server));
    await until(tester, () => _joined(server, '#tea'));
    await tester.tap(find.byTooltip('Add channel'));
    await untilShown(tester, 'Join');
    await tester.enterText(find.byType(TextField), 'co, ffee');
    await tester.tap(find.text('Join'));
    await until(
      tester,
      () => find.text('#coffee').hitTestable().evaluate().isNotEmpty,
    );
    expect(values.of(Setting.openChat, server: 'one').value, '#coffee');
    await until(tester, () => _joined(server, '#coffee'));

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.longPress(find.text('coffee'));
    await untilShown(tester, 'Leave channel');
    await tester.tap(find.text('Leave channel'));
    await until(
      tester,
      () => server.clients.last.heard.contains('PART #coffee'),
    );
    await leave(tester);
  });

  testWidgets('a person who changes their nick stays the open chat', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await open(tester, await phoneOn(server));
    await until(tester, () => _joined(server, '#tea'));
    server.clients.last.say(':bob!u@h PRIVMSG maya :psst');
    await untilShown(tester, 'bob');
    await tester.tap(find.text('bob'));
    await tester.pump(const Duration(milliseconds: 500));
    server.clients.last.say(':bob!u@h NICK :Robert');
    await until(
      tester,
      () => find.text('Robert').hitTestable().evaluate().isNotEmpty,
    );
    expect(values.of(Setting.openChat, server: 'one').value, 'Robert');
    await leave(tester);
  });

  testWidgets('the network names itself where the reader gave no name', (
    tester,
  ) async {
    final server = await ScriptedServer.start(
      answer: (client, line) {
        if (line.startsWith('USER')) {
          client.say(':irc.test 005 maya NETWORK=Fernwood :are supported');
        }
        return false;
      },
    );
    final folders = await phoneOn(server);
    await open(tester, folders);
    expect(find.text('localhost'), findsWidgets);
    await untilShown(tester, 'Fernwood');
    await leave(tester);
    await open(tester, folders);
    expect(find.text('Fernwood'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a server icon loads from the file host of that server alone', (
    tester,
  ) async {
    Future<HttpServer> host(List<Uri> asked) async {
      final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => host.close(force: true));
      host.listen((request) {
        asked.add(request.uri);
        request.response.statusCode = HttpStatus.notFound;
        unawaited(request.response.close());
      });
      return host;
    }

    final asked = <Uri>[];
    final askedElsewhere = <Uri>[];
    final files = 'http://127.0.0.1:${(await host(asked)).port}';
    final other = 'http://127.0.0.1:${(await host(askedElsewhere)).port}';
    for (final icon in ['$other/icon.png', '$files/icon.png']) {
      final server = await ScriptedServer.start(
        answer: (client, line) {
          if (line.startsWith('USER')) {
            client.say(
              ':irc.test 005 maya draft/FILEHOST=$files draft/ICON=$icon '
              ':are supported',
            );
          }
          return false;
        },
      );
      await open(tester, await phoneOn(server));
      await until(tester, () => _joined(server, '#tea'));
      await tester.pump(const Duration(milliseconds: 500));
      await leave(tester);
    }
    expect(askedElsewhere, isEmpty);
    expect(asked, [Uri(path: '/icon.png')]);
  });

  testWidgets('a locked key store says so, and we try again on a tap', (
    tester,
  ) async {
    final keyStore = LockableKeyStore();
    FlutterSecureStoragePlatform.instance = keyStore;
    final server = await ScriptedServer.start();
    final folders = await phoneOn(server);
    keyStore.isLocked = true;
    await open(tester, folders);
    await untilShown(tester, 'Could not read your saved password');
    expect(server.clients, isEmpty);
    keyStore.isLocked = false;
    await tester.tap(find.text('Try again'));
    await until(tester, () => _joined(server, '#tea'));
    expect(find.text('Could not read your saved password'), findsNothing);
    await leave(tester);
  });

  testWidgets('a server that is turned off stays off until we reconnect', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final folders = await phoneOn(server);
    await open(tester, folders);
    await until(tester, () => _joined(server, '#tea'));
    await tester.tap(find.text('localhost').first);
    await untilShown(tester, 'Disconnect');
    await tester.tap(find.text('Disconnect'));
    await untilShown(tester, 'Not connected');
    await leave(tester);

    await open(tester, folders);
    expect(find.text('Not connected'), findsOneWidget);
    await tester.tap(find.text('localhost').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(BottomSheet), findsNothing, reason: 'nothing to offer');
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    await until(tester, () => startup.connections != null);
    await tester.tap(find.text('localhost').first);
    await untilShown(tester, 'Reconnect');
    await tester.tap(find.text('Reconnect'));
    await until(tester, () => server.clients.length == 2);
    await leave(tester);
  });
}

bool _joined(ScriptedServer server, String channel) =>
    server.clients.lastOrNull?.heard.any(
      (line) => line.startsWith('JOIN') && line.contains(channel),
    ) ??
    false;

Finder _mark(Type row, String count) => find.descendant(
  of: find.descendant(of: find.byType(row), matching: find.byType(Badge)),
  matching: find.text(count),
);

List<String?> _texts(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(find.byType(Text))) text.data,
];
