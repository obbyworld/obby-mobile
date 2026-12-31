import 'dart:convert';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/server_chats.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';
import 'package:obby_mobile/features/servers/server_form.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

final String _login = base64.encode(utf8.encode('\x00maya\x00hunter2'));

/// Lets everybody log in, and into #club with the key `sesame`.
bool _answer(ScriptedClient client, String line) {
  final reply = switch (line.split(' ')) {
    ['AUTHENTICATE', 'PLAIN'] => 'AUTHENTICATE +',
    ['AUTHENTICATE', _] =>
      '900 maya maya!u@h maya :Logged in\r\n:irc.test 903 maya :Fine',
    ['JOIN', '#club'] => '475 maya #club :Cannot join channel (+k)',
    _ => null,
  };
  if (reply != null) client.say(':irc.test $reply');
  return reply != null;
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Session sessionOf(WidgetTester tester) => tester
      .state<ObbyAppState>(find.byType(ObbyApp))
      .startup!
      .connections!['one']!;

  Future<ScriptedServer> start({required bool isSecure}) =>
      ScriptedServer.start(
        identity: isSecure ? newIdentity() : null,
        offers: 'sasl=PLAIN',
        answer: _answer,
      );

  Future<void> trust(WidgetTester tester) async {
    await tester.tapText('Check the certificate');
    await tester.tapText('Trust this certificate');
  }

  /// Everything secret that a server heard.
  Iterable<String> secrets(ScriptedServer server) => server.clients
      .expand((client) => client.heard)
      .where((line) => line.contains(_login) || line.contains('sesame'));

  Future<void> edit(
    WidgetTester tester, {
    required int port,
    required bool isSecure,
  }) async {
    await tester.tap(find.byType(NetworkHeader));
    await tester.tapText('Edit connection');
    final portField = find.widgetWithText(TextFormField, 'Port');
    await tester.until(() => portField.evaluate().isNotEmpty);
    final encrypts = find.widgetWithText(
      SwitchListTile,
      'Encrypt the connection',
    );
    if (tester.widget<SwitchListTile>(encrypts).value != isSecure) {
      await tester.tap(encrypts);
      await tester.pump();
    }
    await tester.enterText(portField, '$port');
    await tester.tapText('Save');
  }

  for (final isSecure in [true, false]) {
    testWidgets('saved secrets stay with their address until we agree, '
        '${isSecure ? 'encrypted' : 'in plain text'}', (tester) async {
      final one = await start(isSecure: true);
      final two = await start(isSecure: isSecure);
      final folders = await phoneOn(
        one.port,
        channels: const [],
        change: (values) {
          values.of(Setting.isSecure, server: 'one').value = true;
          values.of(Setting.allowsPlainText, server: 'one').value = false;
        },
      );
      final values = await tester.open(folders);
      await trust(tester);
      await tester.until(() => one.clients.isNotEmpty);
      sessionOf(tester).logIn(account: 'maya', password: 'hunter2');
      await tester.until(() => secrets(one).isNotEmpty);
      await tester.until(() => sessionOf(tester).state.value.me.nick == 'maya');
      sessionOf(tester)
          .send(const CommandJoin(channel: '#club', key: 'sesame'));
      final joined = values.of(Setting.joinedChannels, server: 'one');
      await tester.until(() => joined.value.contains('#club'));

      final question = 'Send your saved passwords to localhost:${two.port}?';
      await edit(tester, port: two.port, isSecure: isSecure);
      await tester.untilShown(question);
      await tester.tapText('Leave them out');
      await tester.until(() => find.byType(ServerForm).evaluate().isEmpty);
      await tester.untilShown('Your saved password is gone. Log in again');
      expect(secrets(two), isEmpty);

      final before = one.clients.length;
      await edit(tester, port: one.port, isSecure: true);
      await tester.until(() => one.clients.length > before);
      await tester.until(
        () => one.clients.last.heard.contains('JOIN #club sesame'),
      );

      await edit(tester, port: two.port, isSecure: isSecure);
      await tester.untilShown(question);
      await tester.tapText(isSecure ? 'Send' : 'Send unencrypted');
      if (isSecure) await trust(tester);
      await tester.until(
        () =>
            secrets(two)
                .toSet()
                .containsAll(['AUTHENTICATE $_login', 'JOIN #club sesame']),
      );
      await tester.leave();
    });
  }

  testWidgets('a channel key leaves unencrypted only after we agreed', (
    tester,
  ) async {
    final server = await start(isSecure: false);
    await tester.open(
      await phoneOn(
        server.port,
        channels: const [],
        change: (values) =>
            values.of(Setting.allowsPlainText, server: 'one').value = false,
      ),
    );
    await tester.until(() => server.clients.isNotEmpty);
    await tester.until(() => sessionOf(tester).state.value.me.nick == 'maya');
    sessionOf(tester).send(const CommandJoin(channel: '#club', key: 'sesame'));
    await tester.until(() => server.clients.last.heard.contains('JOIN #club'));
    tester
        .widget<ServerChats>(find.byType(ServerChats))
        .shell
        .openChat(server: 'one', chat: '#club');
    await tester.tapText('Enter the channel key');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Channel key'),
      'sesame',
    );
    await tester.tapText('Join', of: FilledButton);
    await tester.tapText('Send unencrypted');
    await tester.until(
      () => server.clients.last.heard.contains('JOIN #club sesame'),
    );

    await server.clients.last.hangUp();
    await tester.until(() => server.clients.length == 2);
    await tester.until(
      () => server.clients.last.heard.contains('JOIN #club sesame'),
    );
    await tester.leave();
  });
}
