import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/channels/channel_list_pane.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/chat/composer/composer.dart';
import 'package:obby_mobile/features/servers/server_tile.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  testWidgets(
    'a mention lights up the channel and the server until it is read, '
    'also after a restart',
    (tester) async {
      final server = await ScriptedServer.start();
      final folders = await phoneOn(server.port);
      await tester.open(folders);
      await tester.until(() => hasJoined(server, '#tea'));
      server.clients.last.say(':bob!u@h PRIVMSG #tea :maya: hello');
      await tester.until(() => mark(ChatRow, '1').evaluate().isNotEmpty);
      expect(mark(ServerTile, '1'), findsNothing, reason: 'it is the open one');
      await tester.leave();

      await tester.open(folders);
      await tester.until(() => mark(ChatRow, '1').evaluate().isNotEmpty);
      await tester.longPress(find.text('tea'));
      await tester.untilShown('Mark as read');
      await tester.tap(find.text('Mark as read'));
      await tester.until(() => mark(ChatRow, '1').evaluate().isEmpty);
      await tester.leave();
    },
  );

  testWidgets('a draft marks its chat once the reader leaves, and the list '
      'stands still while they type', (tester) async {
    final server = await ScriptedServer.start();
    await tester.open(
      await phoneOn(
        server.port,
        channels: ['#tea', '#work'],
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = '#tea',
      ),
    );
    await tester.until(() => hasJoined(server, '#work'));
    final field = find.descendant(
      of: find.byType(Composer),
      matching: find.byType(TextField),
    );
    final pencil = find.descendant(
      of: find.byType(ChatRow),
      matching: find.byIcon(Icons.edit_outlined),
    );
    await tester.until(() => field.evaluate().isNotEmpty);
    await tester.enterText(field, 'h');
    await tester.pump(const Duration(seconds: 1));

    var builds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is ChannelListPane) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    for (final text in ['he', 'hel', 'hell', 'hello']) {
      await tester.enterText(field, text);
      await tester.pump(const Duration(milliseconds: 20));
    }
    debugOnRebuildDirtyWidget = null;
    expect(builds, 0);
    expect(pencil, findsNothing);

    await tester.tap(find.text('work'));
    await tester.until(() => pencil.evaluate().isNotEmpty);
    expect(
      find.ancestor(of: pencil, matching: find.byType(ChatRow)),
      findsOneWidget,
    );
    await tester.tap(find.text('tea').first);
    await tester.until(() => find.text('hello').evaluate().isNotEmpty);
    await tester.enterText(field, '');
    await tester.tap(find.text('work').first);
    await tester.pump(const Duration(seconds: 1));
    expect(pencil, findsNothing);

    // What could not be sent comes back to a chat that is not open.
    tester
        .state<ObbyAppState>(find.byType(ObbyApp))
        .startup!
        .drafts
        .add('one', '#tea', const Draft(text: 'not sent'), isKept: false);
    await tester.until(() => pencil.evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('a muted chat counts for itself and not for its server', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final folders = await phoneOn(
      server.port,
      change: (values) => values.of(Setting.openServer).value = '',
    );
    final values = await tester.open(folders);
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last.say(':bob!u@h PRIVMSG #tea :maya: hello');
    await tester.until(() => mark(ServerTile, '1').evaluate().isNotEmpty);
    values.of(Setting.muted, server: 'one', chat: '#tea').value = true;
    await tester.until(() => mark(ServerTile, '1').evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('an invite can be dismissed, and joining answers the next one', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    const invited = 'bob has invited you to join #secret';
    void invite(String nick) =>
        server.clients.last.say(':bob!u@h INVITE $nick #secret');
    invite('ada');
    invite('maya');
    await tester.untilShown(invited);
    expect(find.text(invited), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.until(() => find.text(invited).evaluate().isEmpty);

    invite('maya');
    await tester.untilShown(invited);
    await tester.tap(find.text('Join'));
    await tester.until(() => hasJoined(server, '#secret'));
    await tester.until(() => find.text(invited).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a channel that we join opens, and leaving takes it away', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.tap(find.byTooltip('Add channel'));
    await tester.untilShown('Join');
    await tester.enterText(find.byType(TextField), 'co, ffee');
    await tester.tap(find.text('Join'));
    await tester.until(
      () => find
          .widgetWithText(ChatHeader, 'coffee')
          .hitTestable()
          .evaluate()
          .isNotEmpty,
    );
    expect(values.of(Setting.openChat, server: 'one').value, '#coffee');
    await tester.until(() => hasJoined(server, '#coffee'));

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.longPress(
      find.descendant(
        of: find.byType(ChannelListPane),
        matching: find.text('coffee'),
      ),
    );
    await tester.untilShown('Leave channel');
    await tester.tap(find.text('Leave channel'));
    await tester.until(
      () => server.clients.last.heard.contains('PART #coffee'),
    );
    await tester.leave();
  });

  testWidgets('a person who changes their nick stays the open chat', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last.say(':bob!u@h PRIVMSG maya :psst');
    await tester.untilShown('bob');
    await tester.tap(find.text('bob'));
    await tester.pump(const Duration(milliseconds: 500));
    server.clients.last.say(':bob!u@h NICK :Robert');
    await tester.until(
      () => find.text('Robert').hitTestable().evaluate().isNotEmpty,
    );
    expect(values.of(Setting.openChat, server: 'one').value, 'Robert');
    await tester.untilShown('psst');
    await tester.leave();
  });

  testWidgets(
    'a conversation that we close stays away until somebody writes, also '
    'after a restart',
    (tester) async {
      final server = await ScriptedServer.start();
      final folders = await phoneOn(server.port);
      Future<void> connect() async {
        final before = server.clients.length;
        await tester.open(folders);
        await tester.until(
          () => server.clients.length > before && hasJoined(server, '#tea'),
        );
      }

      final bob = find.descendant(
        of: find.byType(ChatRow),
        matching: find.text('bob'),
      );
      await connect();
      server.clients.last.say(':bob!u@h PRIVMSG maya :psst');
      await tester.until(() => bob.evaluate().isNotEmpty);
      await tester.tap(bob);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.longPress(bob);
      await tester.untilShown('Close conversation');
      await tester.tap(find.text('Close conversation'));
      await tester.until(() => bob.evaluate().isEmpty);
      await tester.leave();

      await connect();
      server.clients.last.say(':bob!u@h PRIVMSG #tea :maya: hello');
      await tester.until(() => mark(ChatRow, '1').evaluate().isNotEmpty);
      expect(bob, findsNothing);
      server.clients.last.say(':bob!u@h PRIVMSG maya :psst again');
      await tester.until(() => bob.evaluate().isNotEmpty);
      await tester.leave();

      await connect();
      await tester.until(() => bob.evaluate().isNotEmpty);
      await tester.leave();
    },
  );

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
    final folders = await phoneOn(server.port);
    await tester.open(folders);
    expect(find.text('localhost'), findsWidgets);
    await tester.untilShown('Fernwood');
    await tester.leave();
    await tester.open(folders);
    expect(find.text('Fernwood'), findsOneWidget);
    await tester.leave();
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
      final values = await tester.open(await phoneOn(server.port));
      await tester.until(() => hasJoined(server, '#tea'));
      final saved = values.of(Setting.icon, server: 'one');
      await tester.until(() => saved.value == icon);
      expect(values.of(Setting.fileHosts, server: 'one').value, [files]);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.leave();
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
    final folders = await phoneOn(server.port);
    keyStore.isLocked = true;
    await tester.open(folders);
    await tester.untilShown('Could not read your saved password');
    expect(server.clients, isEmpty);
    keyStore.isLocked = false;
    await tester.tap(find.text('Try again'));
    await tester.until(() => hasJoined(server, '#tea'));
    expect(find.text('Could not read your saved password'), findsNothing);
    await tester.leave();
  });

  testWidgets('a server that is turned off stays off until we reconnect', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final folders = await phoneOn(server.port);
    await tester.open(folders);
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.tap(find.text('localhost').first);
    await tester.untilShown('Disconnect');
    await tester.tap(find.text('Disconnect'));
    await tester.untilShown('Not connected');
    await tester.leave();

    await tester.open(folders);
    expect(find.text('Not connected'), findsOneWidget);
    await tester.tap(find.text('localhost').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(BottomSheet), findsNothing, reason: 'nothing to offer');
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    await tester.until(() => startup.connections != null);
    await tester.tap(find.text('localhost').first);
    await tester.untilShown('Reconnect');
    await tester.tap(find.text('Reconnect'));
    await tester.until(() => server.clients.length == 2);
    await tester.leave();
  });
}
