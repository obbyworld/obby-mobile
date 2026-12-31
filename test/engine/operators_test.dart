import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';

import 'engine_fixture.dart';
import 'scripted_server.dart';

bool _answer(ScriptedClient client, String line) {
  if (!line.startsWith('OPER ')) return false;
  client.say(
    line == 'OPER admin right'
        ? ':irc.test 381 ada :You are now an operator'
        : ':irc.test 464 ada :Password mismatch',
  );
  return true;
}

/// What a server tells an operator about its bot.
String _aboutBot(String status, {String about = ''}) {
  final bot = {
    'event': 'update',
    'nick': 'helper',
    'status': status,
    'realname': about,
  };
  final info = base64.encode(utf8.encode(jsonEncode(bot)));
  return '@obby.world/bot-info=$info :irc.test TAGMSG ada';
}

Iterable<String> _logins(ScriptedServer server) => server.clients
    .expand((client) => client.heard)
    .where((line) => line.contains('OPER'));

Future<Session> _connect(ScriptedServer server, {bool isSecure = false}) async {
  final phone = await Phone.start()
    ..addServer('one', port: server.port, isSecure: isSecure);
  phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
  return (await phone.connect())['one']!;
}

Future<void> _trust(Session session) async {
  final problem = await session.problem.until((problem) => problem != null);
  session.accept(problem! as UntrustedCertificate);
  await session.untilRegistered();
}

void main() {
  setUpAll(drawFrames);

  test('an operator password never goes over an open link', () async {
    final server = await ScriptedServer.start(answer: _answer);
    final session = await _connect(server);
    await session.untilRegistered();
    expect(await session.logInAsOperator('admin', 'right'), (
      worked: false,
      failure: const SendFailureInsecureLink(),
    ));
    await pumpEventQueue();
    expect(_logins(server), isEmpty);
  });

  test('an operator logs in over an encrypted link', () async {
    final server = await ScriptedServer.start(
      identity: newIdentity(),
      answer: _answer,
    );
    final session = await _connect(server, isSecure: true);
    await _trust(session);
    final wrong = await session.logInAsOperator('admin', 'no');
    expect(
      wrong.failure,
      const SendFailureRefused(code: '464', text: 'Password mismatch'),
    );
    expect(await session.logInAsOperator('admin', 'right'), (
      worked: true,
      failure: null,
    ));
    expect(_logins(server), hasLength(2));
  });

  test('a link stays open while the server asks for encryption', () async {
    final server = await ScriptedServer.start(
      offers: 'cap-notify',
      answer: _answer,
    );
    final session = await _connect(server);
    await session.untilRegistered();
    server.clients.single
      ..say(':irc.test CAP ada NEW :sts=port=6697')
      ..say(':ada!u@h NICK eve');
    await session.state.until((state) => state.me.nick == 'eve');
    expect(session.isEncrypted, isFalse);
    expect(
      (await session.logInAsOperator('admin', 'right')).failure,
      const SendFailureInsecureLink(),
    );
    await pumpEventQueue();
    expect(server.clients, hasLength(1));
    expect(_logins(server), isEmpty);
    await server.stop();
    await session.state.until((state) => state.phase == .disconnected);
    expect(
      (await session.logInAsOperator('admin', 'right')).failure,
      const SendFailureDisconnected(),
    );
  });

  test('an operator logs in where the server asked for encryption', () async {
    final safe = await ScriptedServer.start(
      identity: newIdentity(),
      offers: 'sts=duration=1000',
      answer: _answer,
    );
    final open = await ScriptedServer.start(offers: 'sts=port=${safe.port}');
    final session = await _connect(open);
    await _trust(session);
    final answer = await session.logInAsOperator('admin', 'right');
    expect(answer.worked, isTrue);
    expect(_logins(open), isEmpty);
  });

  /// A server with an active bot, that answers a change of it with [onChange].
  /// The start of a labelled answer never gets its end.
  Future<Session> connectWithBot(List<String> onChange) async {
    final server = await ScriptedServer.start(
      offers: 'message-tags batch labeled-response obby.world/channel-bots',
      answer: (client, line) {
        if (!line.contains('PUSHBOT ')) return false;
        final label = line.split(' ').first;
        for (final said in onChange) {
          client.say(said.replaceFirst('@label', label));
        }
        return true;
      },
    );
    final session = await _connect(server);
    await session.untilRegistered();
    server.clients.single
      ..say(':ada MODE ada :+o')
      ..say(_aboutBot('active'));
    await session.state.until((state) => state.bots.isNotEmpty);
    return session;
  }

  const neverEnds = [
    '@label :irc.test BATCH +1 labeled-response',
    '@batch=1 :irc.test NOTICE ada :Client exiting: helper',
  ];

  test('a bot is changed also when the server never ends that', () async {
    for (final (change, status) in [
      (BotChange.suspend, 'suspended'),
      (BotChange.delete, 'deleted'),
      (BotChange.unsuspend, 'active'),
    ]) {
      final session = await connectWithBot([
        ...neverEnds,
        _aboutBot('active', about: 'news'),
        _aboutBot(status),
      ]);
      expect(await session.changeBot('Helper', change), (
        worked: true,
        failure: null,
      ), reason: '$change');
    }
  });

  test('other news about a bot hides no refusal', () async {
    final session = await connectWithBot([
      _aboutBot('active', about: 'news'),
      '@label :irc.test FAIL PUSHBOT DENIED suspend helper :Not this one',
    ]);
    expect(
      (await session.changeBot('helper', .suspend)).failure,
      isA<SendFailureRefused>().having((it) => it.text, 'text', 'Not this one'),
    );
  });
}
