import 'dart:convert';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';
import 'package:obby_mobile/features/servers/bouncer/network_form.dart';
import 'package:obby_mobile/features/servers/remove_server.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

/// Plays a bouncer that is in #tea on every network.
final class _Bouncer {
  new({this.announces = true, this.wantsLogin = false, this.refusal});

  final bool announces;
  final bool wantsLogin;

  /// Why it deletes no network.
  final String? refusal;
  final networks = <String, String>{
    '7': 'name=Fernwood;host=irc.fernwood.example;port=6697;state=connected',
    '9': 'name=Birch;host=irc.birch.example;state=disconnected',
  };
  final _bound = Expando<String>();
  late final ScriptedServer server;

  Future<void> start() async => server = await ScriptedServer.start(
    offers: [
      if (wantsLogin) 'sasl=PLAIN',
      'soju.im/bouncer-networks',
      if (announces) 'soju.im/bouncer-networks-notify',
    ].join(' '),
    answer: _answer,
  );

  ScriptedClient get control =>
      server.clients.lastWhere((client) => _bound[client] == null);

  Iterable<ScriptedClient> on(String id) =>
      server.clients.where((client) => _bound[client] == id);

  void tell(String id) =>
      control.say(':irc.test BOUNCER NETWORK $id ${networks[id] ?? '*'}');

  bool _answer(ScriptedClient client, String line) {
    switch (line.split(' ')) {
      case ['CAP', 'END']:
        client.answer(line);
        if (_bound[client] != null) {
          client.say(':${client.nick}!u@h JOIN #tea');
        } else if (announces) {
          networks.keys.forEach(tell);
        }
      case ['AUTHENTICATE', 'PLAIN']:
        client.say('AUTHENTICATE +');
      case ['AUTHENTICATE', final login]:
        client.say(
          utf8.decode(base64.decode(login)).endsWith('hunter2')
              ? ':irc.test 900 maya maya!u@h maya :Logged in\r\n'
                    ':irc.test 903 maya :Fine'
              : ':irc.test 904 maya :No',
        );
      case ['BOUNCER', 'BIND', final id]:
        _bound[client] = id;
        if (!networks.containsKey(id)) {
          client.say(
            ':irc.test FAIL BOUNCER INVALID_NETID BIND $id :No such network',
          );
        }
      case ['BOUNCER', 'LISTNETWORKS']:
        networks.keys.forEach(tell);
      case ['BOUNCER', 'ADDNETWORK', final attributes]
          when attributes.contains('host=bad'):
        client.say(
          ':irc.test FAIL BOUNCER INVALID_ATTRIBUTE ADDNETWORK * host '
          ':No such host',
        );
      case ['BOUNCER', 'ADDNETWORK', final attributes]:
        networks['11'] = '$attributes;state=connected';
        tell('11');
        client.say(':irc.test BOUNCER ADDNETWORK 11');
      case ['BOUNCER', 'CHANGENETWORK', final id, final attributes]:
        client.say(':irc.test BOUNCER NETWORK $id $attributes');
        client.say(':irc.test BOUNCER CHANGENETWORK $id');
      case ['BOUNCER', 'DELNETWORK', final id] when !networks.containsKey(id):
        client.say(
          ':irc.test FAIL BOUNCER INVALID_NETID DELNETWORK $id :No such one',
        );
      case ['BOUNCER', 'DELNETWORK', _] when refusal != null:
        client.say(':irc.test FAIL BOUNCER UNKNOWN_ERROR DELNETWORK :$refusal');
      case ['BOUNCER', 'DELNETWORK', final id]:
        networks.remove(id);
        tell(id);
        client.say(':irc.test BOUNCER DELNETWORK $id');
      case _:
        return false;
    }
    return true;
  }
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Startup startupOf(WidgetTester tester) =>
      tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
  Finder field(String label) => find.widgetWithText(TextFormField, label);
  bool isGone(Finder finder) => finder.evaluate().isEmpty;

  Future<ValueStore> open(
    WidgetTester tester,
    _Bouncer bouncer, {
    void Function(ValueStore values)? change,
  }) async {
    await bouncer.start();
    final folders = await phoneOn(
      bouncer.server.port,
      channels: const [],
      change: change,
    );
    return await tester.open(folders);
  }

  Future<void> openMenu(WidgetTester tester, String entry) async {
    await tester.tap(find.byType(NetworkHeader));
    await tester.tapText(entry);
  }

  /// The form of the network before slides away first.
  Future<void> edit(WidgetTester tester, String button) async {
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byTooltip(button));
  }

  /// Somebody says something on the network 7, and it is saved.
  Future<void> hear(WidgetTester tester, _Bouncer bouncer) async {
    bouncer.on('7').single.say(':bob!u@h PRIVMSG #tea :hello');
    await tester.until(
      () =>
          startupOf(tester).news.values
              .any((news) => news.unread.value.isNotEmpty),
    );
  }

  testWidgets('a network of the bouncer comes on the rail and connects', (
    tester,
  ) async {
    final bouncer = _Bouncer();
    final values = await open(tester, bouncer);
    await tester.until(() => networksOf(values, 'one').length == 1);
    await tester.until(() => bouncer.on('7').isNotEmpty);
    final network = networksOf(values, 'one').single;
    expect(values.of(Setting.servers).value, ['one', network]);
    expect(values.of(Setting.serverName, server: network).value, 'Fernwood');
    expect(values.of(Setting.host, server: network).value, 'localhost');
    expect(networkOf(values, network).bouncerNetwork, '7');
    await tester.until(
      () => values
          .of(Setting.joinedChannels, server: network)
          .value
          .contains('#tea'),
    );

    // The next connection leaves it to the bouncer where we are.
    await bouncer.on('7').single.hangUp();
    await tester.until(() => bouncer.on('7').length == 2);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      bouncer.on('7').expand((client) => client.heard),
      isNot(contains(startsWith('JOIN'))),
    );
    await tester.leave();
  });

  testWidgets('the reader picks a network, also where none is announced', (
    tester,
  ) async {
    final bouncer = _Bouncer(announces: false);
    final values = await open(tester, bouncer);
    await tester.untilShown('Birch');
    expect(find.text('Not connected'), findsOneWidget);
    await tester.tapText('Birch');
    await tester.until(() => bouncer.on('9').length == 1);
    expect(networksOf(values, 'one'), hasLength(2));
    await tester.leave();
  });

  testWidgets('the reader adds, changes and removes a network', (tester) async {
    final bouncer = _Bouncer();
    final values = await open(tester, bouncer);
    await tester.untilShown('Birch');
    await tester.tapText('Add network');
    await tester.tapText('Add network', of: FilledButton);
    await tester.untilShown('Server host is required');
    await tester.enterText(field('Server Host'), 'bad');
    await tester.tapText('Add network', of: FilledButton);
    await tester.untilShown('The server refused: No such host');
    await tester.enterText(field('Server Host'), 'irc.moss.example');
    await tester.enterText(field('Nickname'), 'mo');
    await tester.tapText('Add network', of: FilledButton);
    await tester.until(() => isGone(find.byType(NetworkForm)));
    expect(
      bouncer.control.heard,
      contains('BOUNCER ADDNETWORK host=irc.moss.example;nickname=mo'),
    );
    await tester.until(() => bouncer.on('11').isNotEmpty);

    await edit(tester, 'Edit Birch');
    await tester.until(() => field('Network Name').evaluate().isNotEmpty);
    await tester.enterText(field('Network Name'), 'Oak');
    await tester.tapText('Save');
    await tester.untilShown('Oak');
    expect(bouncer.control.heard, contains('BOUNCER CHANGENETWORK 9 name=Oak'));
    await tester.until(() => isGone(find.byType(NetworkForm)));

    await edit(tester, 'Edit Fernwood');
    await tester.tapText('Remove network');
    await tester.untilShown('Remove Fernwood?');
    await tester.tapText('Remove network', of: FilledButton);
    await tester.until(() => !bouncer.networks.containsKey('7'));
    await tester.until(() => networksOf(values, 'one').length == 1);
    await tester.until(() => isGone(find.byType(RemoveServer)));
    await tester.until(() => isGone(find.text('Fernwood')));
    await tester.leave();
  });

  testWidgets('a network that somebody else removed is turned off', (
    tester,
  ) async {
    final bouncer = _Bouncer();
    final values = await open(tester, bouncer);
    await tester.until(() => bouncer.on('7').isNotEmpty);
    final network = networksOf(values, 'one').single;
    bouncer.networks.remove('7');
    bouncer.tell('7');
    final isEnabled = values.of(Setting.isEnabled, server: network);
    await tester.until(() => !isEnabled.value);
    expect(networksOf(values, 'one'), [network]);
    await tester.leave();
  });

  testWidgets('a network the bouncer does not have goes off and says why', (
    tester,
  ) async {
    final bouncer = _Bouncer();
    final values = await open(
      tester,
      bouncer,
      change: (values) {
        values.of(Setting.bouncer, server: 'two').value = 'one';
        values.of(Setting.nick, server: 'two').value = 'maya';
        values.of(Setting.bouncerNetwork, server: 'two').value = '13';
        values.of(Setting.servers).value = ['one', 'two'];
        values.of(Setting.openServer).value = 'two';
      },
    );
    await tester.untilShown('Your bouncer does not have this network any more');
    expect(values.of(Setting.isEnabled, server: 'two').value, isFalse);
    expect(find.text('Connecting'), findsNothing);
    await tester.tapText('Remove network');
    await tester.tapText('Remove network', of: FilledButton);
    await tester.until(() => isGone(find.byType(RemoveServer)));
    expect(values.of(Setting.servers).value, isNot(contains('two')));
    await tester.leave();
  });

  testWidgets('a network and its chats stay while the bouncer keeps it', (
    tester,
  ) async {
    final bouncer = _Bouncer(refusal: 'Not today');
    final values = await open(tester, bouncer);
    await tester.until(() => bouncer.on('7').isNotEmpty);
    final network = networksOf(values, 'one').single;
    await hear(tester, bouncer);
    await edit(tester, 'Edit Fernwood');
    await tester.tapText('Remove network');
    await tester.untilShown('Remove Fernwood?');
    await tester.tapText('Remove network', of: FilledButton);
    await tester.untilShown('The server refused: Not today');
    expect(networksOf(values, 'one'), [network]);
    expect(
      await hasHistory(networkOf(values, network), startupOf(tester).history!),
      isTrue,
    );
    await tester.leave();
  });

  testWidgets('the chats of every network go with their bouncer', (
    tester,
  ) async {
    final bouncer = _Bouncer(wantsLogin: true);
    final values = await open(tester, bouncer);
    await tester.until(() => bouncer.on('7').isNotEmpty);
    final network = networksOf(values, 'one').single;
    await hear(tester, bouncer);
    Future<bool> hasChats() =>
        hasHistory(networkOf(values, network), startupOf(tester).history!);

    final other = _Bouncer(wantsLogin: true);
    await other.start();
    await openMenu(tester, 'Edit connection');
    await tester.until(() => field('Port').evaluate().isNotEmpty);
    await tester.enterText(field('Port'), '${other.server.port}');
    await tester.tapText('Save');
    await tester.untilShown('Move your saved chats?');
    await tester.tapText('Move');
    await tester.until(() => other.on('7').isNotEmpty);
    expect(await hasChats(), isTrue);

    // Then to an account, and from there to another one.
    for (final account in ['maya', 'mia']) {
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('maya').last);
      await tester.tapText(
        account == 'maya' ? 'Log in' : 'Log in to another account',
      );
      await tester.until(() => field('Password').evaluate().isNotEmpty);
      await tester.enterText(field('Account name'), account);
      await tester.enterText(field('Password'), 'hunter2');
      await tester.tapText('Log in', of: FilledButton);
      await tester.tapText('Send unencrypted');
      if (account == 'mia') await tester.tapText('Move');
      final connections = other.on('7').length;
      await tester.until(() => networkOf(values, network).login == account);
      await tester.until(() => other.on('7').length > connections);
      final session = startupOf(tester).connections![network]!;
      await tester.draw(
        session.untilSaved('#tea', (texts) => texts.isNotEmpty),
      );
    }
    await tester.leave();
  });

  testWidgets('a bouncer leaves, comes back and goes with its networks', (
    tester,
  ) async {
    final bouncer = _Bouncer();
    final values = await open(tester, bouncer);
    await tester.until(() => bouncer.on('7').isNotEmpty);
    final network = networksOf(values, 'one').single;
    final isEnabled = values.of(Setting.isEnabled, server: network);
    await openMenu(tester, 'Disconnect');
    await tester.until(() => !isEnabled.value);
    await openMenu(tester, 'Reconnect');
    await tester.until(() => bouncer.on('7').length == 2);
    expect(isEnabled.value, isTrue);

    await openMenu(tester, 'Remove server');
    await tester.untilShown('This also removes its networks: Fernwood');
    await tester.tapText('Remove server', of: FilledButton);
    await tester.until(() => values.of(Setting.servers).value.isEmpty);
    await tester.until(() => startupOf(tester).news.isEmpty);
    await tester.until(() => isGone(find.byType(RemoveServer)));
    await tester.leave();
  });

  testWidgets('one login brings back the bouncer and its networks', (
    tester,
  ) async {
    final bouncer = _Bouncer(wantsLogin: true);
    final values = await open(
      tester,
      bouncer,
      change: (values) {
        values.of(Setting.account, server: 'one').value = 'maya';
        values.of(Setting.bouncer, server: 'two').value = 'one';
        values.of(Setting.nick, server: 'two').value = 'maya';
        values.of(Setting.bouncerNetwork, server: 'two').value = '7';
        values.of(Setting.servers).value = ['one', 'two'];
      },
    );
    await tester.untilShown('Your saved password is gone. Log in again');
    Future<void> logIn(String password) async {
      await tester.enterText(field('Password'), password);
      await tester.tapText('Log in', of: FilledButton);
      await tester.tapText('Send unencrypted');
    }

    await tester.tapText('Log in');
    await tester.until(() => field('Password').evaluate().isNotEmpty);
    await logIn('wrong');
    await tester.untilShown(
      'Sign-in failed. Check the account name and password',
    );
    expect(bouncer.on('7'), isEmpty);
    await logIn('hunter2');
    await tester.until(() => bouncer.on('7').isNotEmpty);
    await tester.until(
      () => values
          .of(Setting.joinedChannels, server: 'two')
          .value
          .contains('#tea'),
    );
    expect(values.of(Setting.servers).value, ['one', 'two']);
    await tester.leave();
  });

  testWidgets('a server that is no bouncer cannot send us networks', (
    tester,
  ) async {
    final bouncer = _Bouncer();
    final values = await open(tester, bouncer);
    await tester.until(() => bouncer.on('7').isNotEmpty);
    final network = networksOf(values, 'one').single;
    bouncer
        .on('7')
        .single
        .say(':irc.test BOUNCER NETWORK 13 name=Other;state=connected');
    await tester.pump(const Duration(milliseconds: 500));
    expect(values.of(Setting.servers).value, ['one', network]);
    await tester.leave();
  });
}
