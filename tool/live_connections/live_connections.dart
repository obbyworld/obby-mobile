// Printing is what this program is for.
// ignore_for_file: avoid_print

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';

import '../../test/engine/engine_fixture.dart';
import 'raw_client.dart';

const Map<String, ({int plain, int secure})> _servers = {
  'obby': (plain: 16667, secure: 16697),
  'ergo': (plain: 6667, secure: 6697),
};

/// Checks the connections against the two test servers of `make server`:
///
///     flutter test tool/live_connections/live_connections.dart
void main() {
  setUpAll(drawFrames);

  test('both servers through a cut and a restart', () async {
    final run = DateTime.now().millisecondsSinceEpoch % 100000;
    final channel = '#conn$run';
    final phone = await Phone.start();
    final cables = <String, Cable>{};
    for (final MapEntry(key: id, value: ports) in _servers.entries) {
      final cable = cables[id] = await Cable.to(ports.secure);
      addTearDown(cable.remove);
      phone.addServer(
        id,
        port: cable.port,
        isSecure: true,
        nick: 'connada$run',
        channels: [channel],
      );
    }
    var connections = await phone.connect();

    for (final id in _servers.keys) {
      final session = connections[id]!;
      await _enter(session);
      await session.targets.until((it) => it.any((chat) => chat.isChannel));
      print('$id: registered, ${session.state.value.caps.length} capabilities');
    }

    await Future.wait([
      for (final MapEntry(key: id, value: ports) in _servers.entries)
        _talk(
          connections[id]!,
          cables[id]!,
          ports.plain,
          channel,
          run,
          'burst',
        ),
    ]);

    final talkers = <String, List<RawClient>>{};
    for (final MapEntry(key: id, value: ports) in _servers.entries) {
      talkers[id] = [
        // One server takes only 32 connections in ten minutes.
        await RawClient.connect(ports.plain, 'connaway$run'),
      ];
      for (final talker in talkers[id]!) {
        talker.say('JOIN $channel');
        await talker.heard(' 366 ');
      }
    }
    // The app is closed while others talk.
    final closed = phone.restart();
    for (final talker in talkers.values.expand((all) => all)) {
      for (var i = 0; i < 6; i++) {
        talker.say('PRIVMSG $channel :while away $i of ${talker.nick}');
      }
    }
    connections = await closed;
    for (final id in _servers.keys) {
      final session = connections[id]!;
      await session.untilRegistered();
      await _compare(id, session, talkers[id]!.first, channel);
      for (final talker in talkers[id]!) {
        await talker.quit();
      }
      session.send(CommandPart(channel: channel));
      await phone.values
          .of(Setting.joinedChannels, server: id)
          .until((names) => names.isEmpty);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a websocket', () async {
    final phone = await Phone.start()
      ..addServer('one', port: 18080, nick: 'connsocket');
    phone.values.of(Setting.webSocketPath, server: 'one').value = '/';
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.send(
      CommandSend(id: Session.newId(), target: 'connsocket', text: 'hällo'),
    );
    await session.untilSaved('connsocket', (texts) => texts.contains('hällo'));
  });

  test('two accounts on one server, each with a client of its own', () async {
    final run = DateTime.now().millisecondsSinceEpoch % 100000;
    final accounts = <String>[];
    // This has to run after the phone has left.
    addTearDown(() async {
      for (final account in accounts) {
        await _unregister(account, password: 'conn-password-$run');
      }
    });
    final phone = await Phone.start();
    for (final name in ['connada', 'connbob']) {
      phone.addServer(name, port: 6697, isSecure: true, nick: '$name$run');
    }
    final connections = await phone.connect();
    for (final name in ['connada', 'connbob']) {
      final session = connections[name]!;
      await _enter(session);
      session.send(
        CommandRegister(
          registration: Registration(password: 'conn-password-$run'),
        ),
      );
      accounts.add('$name$run');
      // It connects again by itself, now with the account.
      await session.events.firstWhere(
        (events) => events.any((event) => event is ObbyEventLoggedIn),
      );
      await phone.values
          .of(Setting.account, server: name)
          .until((account) => account.isNotEmpty);
      await session.state.until((it) => it.phase != .registered);
      final state = await session.state.until((it) => it.phase == .registered);
      print('$name: logged in as ${state.me.account}');
    }
    final (ada, bob) = (connections['connada']!, connections['connbob']!);
    ada.send(
      CommandSend(
        id: Session.newId(),
        target: 'connbob$run',
        text: 'hello bob',
      ),
    );
    await bob.untilSaved('connada$run', (texts) => texts.contains('hello bob'));
    await ada.untilSaved('connbob$run', (texts) => texts.contains('hello bob'));

    final again = await phone.restart();
    for (final name in ['connada', 'connbob']) {
      final session = again[name]!;
      await session.state.until(
        (it) => it.phase == ConnectionPhase.registered && it.me.account != null,
      );
      expect(session.problem.value, isNull);
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}

/// Accepts the server's certificate, unless the system trusts it.
Future<void> _enter(Session session) async {
  await soon(
    () =>
        session.problem.value != null ||
        session.state.value.phase == ConnectionPhase.registered,
  );
  if (session.problem.value case final UntrustedCertificate refused) {
    session.accept(refused);
  }
  await session.untilRegistered();
}

/// Many people talk at once and the link breaks in the middle.
Future<void> _talk(
  Session session,
  Cable cable,
  int port,
  String channel,
  int run,
  String text,
) async {
  final watcher = await RawClient.connect(port, 'connwatch$run');
  watcher.say('JOIN $channel');
  await watcher.heard(' 366 ');
  final talkers = [
    for (var i = 0; i < 3; i++) await RawClient.connect(port, 'conn$i$run'),
  ];
  for (final talker in talkers) {
    talker.say('JOIN $channel');
    await talker.heard(' 366 ');
  }
  for (final talker in talkers) {
    for (var i = 0; i < 12; i++) {
      talker.say('PRIVMSG $channel :$text $i of ${talker.nick}');
    }
  }
  await session.untilSaved(channel, (texts) => texts.length > 15);
  final joins = cable.joins;
  cable.cut();
  await soon(() => cable.joins > joins);
  await session.untilRegistered();
  await watcher.heard(' PRIVMSG $channel ', times: 3 * 12);
  await _compare(session.server, session, watcher, channel);
  for (final talker in [...talkers, watcher]) {
    await talker.quit();
  }
}

/// The saved history has to be what the server says, in its order.
Future<void> _compare(
  String id,
  Session session,
  RawClient other,
  String channel,
) async {
  final real = await other.historyOf(channel);
  final history = session.historyOf(channel).read;
  Future<HistoryWindow> read() =>
      history.window(session.keyOf(channel), limit: 500);
  final waited = Stopwatch()..start();
  late HistoryWindow window;
  late List<ChatMessage> ours;
  do {
    window = await read();
    ours = [
      for (final row in window.messages)
        if (row.message.kind is MessageKindPrivmsg) row.message,
    ];
    await Future<void>.delayed(const Duration(milliseconds: 50));
  } while (ours.length < real.length &&
      waited.elapsed < const Duration(seconds: 10));
  print(
    '$id: server ${real.length}, saved ${ours.length}, '
    'older edge ${window.older}',
  );
  expect(ours.map((it) => it.msgid), real.map((it) => it.msgid));
  expect(ours.map((it) => it.text), real.map((it) => it.text));
}

/// Leaves the server without the account we made.
Future<void> _unregister(String account, {required String password}) async {
  // The server keeps the nick for whoever is logged in.
  final client = await RawClient.connect(6667, 'clean$account');
  client
    ..say('NS IDENTIFY $account $password')
    ..say('NS UNREGISTER $account');
  final asked = await client.heard('UNREGISTER $account ');
  client.say('NS UNREGISTER ${asked.split('UNREGISTER ').last}');
  await client.heard('ERROR ');
}
