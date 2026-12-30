import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'engine_fixture.dart';
import 'scripted_server.dart';

void main() {
  setUpAll(drawFrames);

  test('talks to a server without any extension', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final session = (await phone.connect())['one']!;

    await session.untilRegistered();
    expect(session.state.value.me.nick, 'ada');
    await session.targets.until((targets) => targets.length == 1);
    final members = session.membersOf('#tea')..addListener(() {});
    await members.until((members) => members.length == 2);

    server.clients.single
      ..say(':bob!u@h PRIVMSG #tea :first')
      ..say(':bob!u@h PRIVMSG #tea :second');
    await session.untilSaved('#tea', (texts) => texts.contains('second'));
    expect(
      (await session.texts('#tea')).where((text) => !text.contains('join')),
      containsAllInOrder(['first', 'second']),
    );

    session.send(
      CommandSend(id: Session.newId(), target: '#tea', text: 'hello'),
    );
    await soon(
      () => server.clients.single.heard.contains('PRIVMSG #tea hello'),
    );
    await session.untilSaved('#tea', (texts) => texts.lastOrNull == 'hello');
  });

  test('comes back by itself with its chats after the link dropped', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    server.clients.single.say(':bob!u@h PRIVMSG #tea :before');
    await session.untilSaved('#tea', (texts) => texts.contains('before'));

    await server.clients.single.hangUp();
    await soon(() => server.clients.length == 2);
    await soon(() => server.clients.last.heard.contains('JOIN #tea'));
    server.clients.last.say(':bob!u@h PRIVMSG #tea :after');
    await session.untilSaved('#tea', (texts) => texts.contains('after'));
  });

  test('knows its chats after a restart, before the server answers', () async {
    var isSilent = false;
    final server = await ScriptedServer.start(answer: (_, _) => isSilent);
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    server.clients.single
      ..say(':bob!u@h PRIVMSG #tea :in the channel')
      ..say(':Bob[away]!u@h PRIVMSG ada :in private');
    await session.untilSaved('bob[away]', (texts) => texts.isNotEmpty);

    isSilent = true;
    final later = (await phone.restart())['one']!;
    final targets = await later.targets.until((targets) => targets.length == 2);
    expect(targets.map((target) => target.name), ['#tea', 'Bob[away]']);
    expect(later.state.value.phase, isNot(ConnectionPhase.registered));
  });

  test('stops at an unknown certificate until the reader accepts it', () async {
    final server = await ScriptedServer.start(identity: newIdentity());
    final phone = await Phone.start()
      ..addServer('one', port: server.port, isSecure: true);
    final session = (await phone.connect())['one']!;

    final problem = await session.problem.until((problem) => problem != null);
    expect(server.clients.expand((client) => client.heard), isEmpty);
    session.accept(problem! as UntrustedCertificate);
    await session.untilRegistered();
    expect(session.problem.value, isNull);
  });

  test('follows a wish for encryption, also after a restart', () async {
    final safe = await ScriptedServer.start(
      identity: newIdentity(),
      offers: 'sts=duration=1000',
    );
    final plain = await ScriptedServer.start(offers: 'sts=port=${safe.port}');
    final phone = await Phone.start()
      ..addServer('one', port: plain.port);
    final session = (await phone.connect())['one']!;
    final problem = await session.problem.until((problem) => problem != null);
    session.accept(problem! as UntrustedCertificate);
    await session.untilRegistered();
    for (final client in plain.clients) {
      expect(client.heard, isNot(contains(startsWith('CAP END'))));
    }

    final visits = plain.clients.length;
    await (await phone.restart())['one']!.untilRegistered();
    expect(plain.clients, hasLength(visits));
  });

  test('an encrypted server never gets plain text', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, isSecure: true);
    final session = (await phone.connect())['one']!;
    await session.problem.until((problem) => problem is Unreachable);
    await soon(() => server.clients.length >= 2);
    expect(
      server.clients.expand((client) => client.heard),
      isNot(contains(startsWith('NICK'))),
    );
    expect(
      server.clients.expand((client) => client.heard),
      isNot(contains(startsWith('CAP'))),
    );
  });

  test('does not connect without a password it had', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.account, server: 'one').value = 'ada';
    final session = (await phone.connect())['one']!;
    await session.problem.until((problem) => problem is PasswordMissing);
    phone.networkChanges.add(null);
    await pumpEventQueue();
    expect(server.clients, isEmpty);
  });

  test('connects once the key store answers', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.keyStore.isLocked = true;
    final session = (await phone.connect())['one']!;
    await session.problem.until((problem) => problem is PasswordMissing);
    phone.keyStore.isLocked = false;
    phone.networkChanges.add(null);
    await session.untilRegistered();
  });

  test('says when the server refuses the password', () async {
    final server = await ScriptedServer.start(
      identity: newIdentity(),
      offers: 'sasl=PLAIN',
      answer: (client, line) {
        if (!line.startsWith('AUTHENTICATE')) return false;
        client.say(
          line.endsWith('PLAIN')
              ? 'AUTHENTICATE +'
              : ':irc.test 904 ada :SASL authentication failed',
        );
        return true;
      },
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port, isSecure: true);
    phone.values.of(Setting.account, server: 'one').value = 'ada';
    await phone.savePassword('one', 'hunter2');
    final session = (await phone.connect())['one']!;
    final refused = await session.problem.until((problem) => problem != null);
    session.accept(refused! as UntrustedCertificate);
    final failed = await session.problem.until(
      (problem) => problem is LoginFailed,
    );
    expect((failed! as LoginFailed).reason, isNotNull);
    await soon(() => session.state.value.phase == .disconnected);
    expect(session.problem.value, isA<LoginFailed>());
  });

  test('logs in by itself after making an account', () async {
    final server = await ScriptedServer.start(
      offers: 'sasl=PLAIN draft/account-registration',
      answer: answerRegistration,
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.send(
      const CommandRegister(registration: Registration(password: 'hunter2')),
    );
    final login = base64.encode(utf8.encode('\x00ada\x00hunter2'));
    await soon(() => server.clients.last.heard.contains('AUTHENTICATE $login'));
    expect(phone.values.of(Setting.account, server: 'one').value, 'ada');
    await soon(() => server.clients.last.heard.contains('JOIN #tea'));
  });

  test('checks every link when the network changes', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    phone.networkChanges.add(null);
    await soon(() => server.clients.single.heard.last.startsWith('PING'));
  });

  test('keeps the channels, their keys and their new names', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    final joined = phone.values.of(Setting.joinedChannels, server: 'one');
    await session.untilRegistered();
    session
      ..send(const CommandJoin(channel: '#tea', key: 'sesame'))
      ..send(const CommandJoin(channel: '#coffee'));
    await joined.until((names) => names.length == 2);
    phone.values.of(Setting.channelTree, server: 'one').value = [
      '#coffee',
      {
        'id': 'x',
        'name': 'Hot',
        'open': true,
        'items': ['#tea'],
      }, //
    ];
    await pumpEventQueue();

    server.clients.single.say(':irc.test RENAME #coffee #Cacao :better');
    await joined.until((names) => names.contains('#Cacao'));
    expect(
      phone.values.of(Setting.channelTree, server: 'one').value.first,
      '#cacao',
    );
    session.send(const CommandPart(channel: '#cacao'));
    server.clients.single.say(':ada!u@h PART #Cacao');
    await joined.until((names) => names.length == 1);

    await phone.restart();
    await soon(() => server.clients.last.heard.contains('JOIN #tea sesame'));
  });

  test('a broken history does not keep us offline', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    sqlite3.open('${phone.folder.path}/history.db')
      ..execute('ALTER TABLE messages RENAME TO gone')
      ..close();
    final connections = await phone.connect();
    await soon(
      () => server.clients.firstOrNull?.heard.contains('JOIN #tea') ?? false,
    );
    await connections.savingFailure.until((code) => code != null);
  });

  test('draws many changes at once', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.targets.until((targets) => targets.isNotEmpty);

    var frames = 0;
    var changes = 0;
    void count(Duration _) => frames++;
    SchedulerBinding.instance.addPersistentFrameCallback(count);
    session.targets.addListener(() => changes++);
    for (var i = 0; i < 2000; i++) {
      server.clients.single.say(':bob!u@h PRIVMSG #tea :$i');
    }
    await session.untilSaved('#tea', (texts) => texts.lastOrNull == '1999');
    final newest = (await phone.disk.read.window(session.keyOf('#tea')))
        .messages
        .last
        .message
        .key;
    await session.targets.until(
      (targets) => targets.first.newest?.seq == newest.seq,
    );
    expect(changes, inInclusiveRange(1, frames));
  });

  test('a flood and an endless line leave the other server alone', () async {
    final (loud, calm) = (
      await ScriptedServer.start(),
      await ScriptedServer.start(),
    );
    final phone = await Phone.start()
      ..addServer('loud', port: loud.port, channels: ['#tea'])
      ..addServer('calm', port: calm.port, channels: ['#tea']);
    final connections = await phone.connect();
    await connections['loud']!.untilRegistered();
    await connections['calm']!.untilRegistered();

    loud.clients.single
      ..say('x' * 5000000)
      ..say(
        [for (var i = 0; i < 10000; i++) ':bob!u@h PRIVMSG #tea :$i']
            .join('\r\n'),
      );
    calm.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    await connections['calm']!.untilSaved(
      '#tea',
      (texts) => texts.contains('hello'),
    );
    expect(await connections['loud']!.texts('#tea'), isNot(contains('9999')));
    await connections['loud']!.untilSaved(
      '#tea',
      (texts) => texts.lastOrNull == '9999',
    );
    expect(loud.clients, hasLength(1));
  });

  test('a silent server is left after a while', () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(silent.close);
    silent.listen((_) {});
    final phone = await Phone.start()
      ..addServer('one', port: silent.port, isSecure: true);
    final session = (await phone.connect())['one']!;
    await session.problem.until(
      (problem) => problem is Unreachable,
      patience: const Duration(seconds: 20),
    );
  });

  test('leaves a server and keeps the others', () async {
    final (one, two) = (
      await ScriptedServer.start(),
      await ScriptedServer.start(),
    );
    final phone = await Phone.start()
      ..addServer('one', port: one.port)
      ..addServer('two', port: two.port);
    final connections = await phone.connect();
    await connections['one']!.untilRegistered();
    await connections['two']!.untilRegistered();

    await connections.remove('one');
    expect(connections['one'], isNull);
    await soon(() => one.clients.single.heard.last.startsWith('QUIT'));
    connections['two']!.send(const CommandJoin(channel: '#still'));
    await soon(() => two.clients.single.heard.contains('JOIN #still'));
    await soon(
      () => phone.values
          .of(Setting.joinedChannels, server: 'two')
          .value
          .contains('#still'),
    );
  });
}
