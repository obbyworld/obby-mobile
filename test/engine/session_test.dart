import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/live_value.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/engine/transport/login.dart';
import 'package:obby_mobile/engine/without_window.dart';
import 'package:obby_mobile/engine/worker_calls.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../data/db/history_fixture.dart';
import 'engine_fixture.dart';
import 'scripted_server.dart';

ProviderToken _token({String text = 't0ken', String provider = ''}) => (
  secret: Secret(text),
  issuer: 'https://id.example.test',
  clientId: 'obby',
  scopes: 'openid',
  provider: provider,
);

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
    final carol = session.personOf('Carol')..addListener(() {});
    final dave = session.personOf('dave')..addListener(() {});
    server.clients.single.say(':carol!u@h JOIN #tea');
    await carol.until((carol) => carol != null);
    server.clients.single.say(':carol!u@h NICK :Dave');
    await dave.until((dave) => dave?.nick == 'Dave');
    await carol.until((carol) => carol == null);
    server.clients.single.say(':Dave!u@h PART #tea');
    await members.until((members) => members.length == 2);
    await dave.until((dave) => dave == null);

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

  test('asks who wrote since it last heard of everybody', () async {
    var endsAnswers = true;
    final asked = <String>[];
    final server = await ScriptedServer.start(
      offers: 'draft/chathistory batch server-time message-tags',
      answer: (client, line) {
        if (line.startsWith('CHATHISTORY')) {
          final [_, how, name, ...] = line.split(' ');
          final kind = how == 'TARGETS' ? 'draft/chathistory-targets' : null;
          if (kind != null) asked.add(name);
          client
            ..say(':irc.test BATCH +b ${kind ?? 'chathistory $name'}')
            ..say(':irc.test BATCH -b');
          return true;
        }
        return !endsAnswers && line.startsWith('PING obby-caught-up');
      },
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    var session = (await phone.connect())['one']!;
    void hear(int second, String nick) => server.clients.last.say(
      '@time=2026-03-02T09:00:$second.000Z :$nick!u@h PRIVMSG ada :hi',
    );
    Future<void> start() async {
      session = (await phone.restart())['one']!;
      await session.untilRegistered();
    }

    await session.events
        .expand((events) => events)
        .firstWhere((event) => event is ObbyEventCaughtUp);
    hear(10, 'bob');
    await session.untilSaved('bob', (texts) => texts.isNotEmpty);
    await start();
    await soon(() => session.isCaughtUp.value);
    await session.finishSaving();

    endsAnswers = false;
    await start();
    await soon(() => asked.length == 3);
    hear(50, 'carol');
    await session.untilSaved('carol', (texts) => texts.isNotEmpty);
    await session.reopenChat('dave');
    expect(session.isCaughtUp.value, isFalse);
    await server.clients.last.hangUp();
    await soon(() => asked.length == 4);
    await start();
    await soon(() => asked.length == 5);
    final bobWrote = DateTime.utc(2026, 3, 2, 9, 0, 10);
    for (final since in asked.skip(2)) {
      final moment = DateTime.parse(since.split('=').last);
      expect(bobWrote.difference(moment).inSeconds, 0);
    }
  });

  test('waits only so long for a server that never says that is all', () async {
    final server = await ScriptedServer.start(
      offers: 'draft/chathistory batch server-time message-tags',
      answer: (_, line) =>
          line.startsWith('CHATHISTORY') ||
          line.startsWith('PING obby-caught-up'),
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    server.clients.single.say(':bob!u@h PRIVMSG ada :hi');
    await session.untilSaved('bob', (texts) => texts.isNotEmpty);
    await session.settle(patience: const Duration(milliseconds: 500));
    expect(session.isCaughtUp.value, isFalse);
    expect(await session.texts('bob'), ['hi']);
  });

  test('counts at the start by the rules it has now', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    server.clients.single.say(':eve!u@h PRIVMSG ada :psst');
    await session.untilSaved('eve', (texts) => texts.isNotEmpty);
    final network = session.keyOf('').network;
    Future<int> unread() async =>
        (await phone.disk.read.summaries(network)).single.unread;
    expect(await unread(), 1);

    await phone.disconnect();
    phone.values.of(Setting.ignoreList).value = ['eve!*@*'];
    await phone.restart();
    var count = 1;
    while (count > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      count = await unread();
    }
  });

  test('stops at an unknown certificate until the reader accepts it', () async {
    final server = await ScriptedServer.start(identity: newIdentity());
    final phone = await Phone.start()
      ..addServer('one', port: server.port, isSecure: true);
    final session = (await phone.connect())['one']!;

    final problem = await session.problem.until((problem) => problem != null);
    expect(server.clients.expand((client) => client.heard), isEmpty);
    var tries = 0;
    void count() => tries++;
    session.problem.addListener(count);
    phone.networkChanges.add(null);
    // Another network can lead to the real server.
    await soon(() => tries == 1);
    session.problem.removeListener(count);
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
    expect((failed! as LoginFailed).reason, SaslFailure.rejected);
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

  group('a token of a provider', () {
    Future<(ScriptedServer, Phone, Session)> start({
      required bool isTaken,
      String account = '',
    }) async {
      final server = await ScriptedServer.start(
        offers: 'sasl=PLAIN,IRCV3BEARER',
        answer: (client, line) {
          switch (line.split(' ')) {
            case ['AUTHENTICATE', 'IRCV3BEARER' || 'PLAIN']:
              client.say('AUTHENTICATE +');
            case ['AUTHENTICATE', final answer]:
              final login = utf8.decode(base64.decode(answer));
              final isToken = login.contains('jwt') || login.contains('opaque');
              client.say(
                isToken && !isTaken || login.contains('refused')
                    ? ':irc.test 904 ada :No'
                    : ':irc.test 900 ada ada!u@h ada :Logged in\r\n'
                          ':irc.test 903 ada :Fine',
              );
            case _:
              return false;
          }
          return true;
        },
      );
      final phone = await Phone.start()
        ..addServer('one', port: server.port, channels: ['#tea']);
      phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
      phone.values.of(Setting.account, server: 'one').value = account;
      if (account.isNotEmpty) await phone.savePassword('one', 'hunter2');
      final session = (await phone.connect())['one']!;
      await session.untilRegistered();
      return (server, phone, session);
    }

    final login = base64.encode(utf8.encode('\x00jwt\x00t0ken'));
    SecretId secret(Phone phone, SecretKind kind) =>
        secretOf(phone.values, 'one', kind);

    test(
      'brings the account that the server names, then our channels',
      () async {
        final (server, phone, session) = await start(isTaken: true);
        session.signIn(_token());
        await soon(() => server.clients.length == 3);
        await soon(() => server.clients.last.heard.contains('JOIN #tea'));
        expect(server.clients[1].heard, contains('AUTHENTICATE $login'));
        expect(server.clients[1].heard, isNot(contains('JOIN #tea')));
        expect(server.clients.last.heard, contains('AUTHENTICATE $login'));
        expect(phone.values.of(Setting.account, server: 'one').value, 'ada');
        expect(phone.values.of(Setting.usesToken, server: 'one').value, isTrue);
        expect(
          (await phone.secrets.read(secret(phone, .oauthToken)))?.reveal(),
          't0ken',
        );
      },
    );

    test('and a password never stay saved together', () async {
      final (server, phone, session) = await start(
        isTaken: true,
        account: 'ada',
      );
      final password = secret(phone, .accountPassword);
      session.signIn(_token());
      await soon(() => server.clients.length == 3);
      await session.untilRegistered();
      expect(await phone.secrets.read(password), isNull);
      session.logIn(account: 'ada', password: 'hunter2');
      final usesToken = phone.values.of(Setting.usesToken, server: 'one');
      await soon(() => !usesToken.value);
      Secret? saved;
      while (saved == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        saved = await phone.secrets.read(password);
      }
      expect(saved.reveal(), 'hunter2');
      expect(await phone.secrets.read(secret(phone, .oauthToken)), isNull);
    });

    test('that the server refuses leaves the saved login as it was', () async {
      final (server, phone, session) = await start(
        isTaken: false,
        account: 'ada',
      );
      session.signIn(_token());
      await session.problem.until((problem) => problem is LoginFailed);
      expect(server.clients.last.heard, isNot(contains('JOIN #tea')));
      expect(phone.values.of(Setting.account, server: 'one').value, 'ada');
      expect(phone.values.of(Setting.usesToken, server: 'one').value, isFalse);
      expect(await phone.secrets.read(secret(phone, .oauthToken)), isNull);
      session.giveUpLogin();
      await soon(() => server.clients.last.heard.contains('JOIN #tea'));
      expect(server.clients.last.heard, contains('AUTHENTICATE PLAIN'));
    });

    test(
      'that the server refuses leaves the saved provider as it was',
      () async {
        final home = base64.encode(utf8.encode('home\x00opaque\x00t0ken'));
        final (server, phone, session) = await start(isTaken: true);
        final provider = phone.values.of(Setting.tokenProvider, server: 'one');
        session.signIn(_token(provider: 'home'));
        await soon(() => server.clients.length == 3);
        await soon(() => server.clients.last.heard.contains('JOIN #tea'));
        await session.savedSecrets;
        expect(provider.value, 'home');
        session.signIn(_token(text: 'refused', provider: 'corp'));
        await session.problem.until((problem) => problem is LoginFailed);
        expect(provider.value, 'home');
        session.giveUpLogin();
        await soon(() => server.clients.last.heard.contains('JOIN #tea'));
        expect(server.clients.last.heard, contains('AUTHENTICATE $home'));
      },
    );

    test('stays with us until the key store has it', () async {
      final (server, phone, session) = await start(isTaken: true);
      phone.keyStore.refused = .oauthToken;
      session.signIn(_token());
      await soon(() => server.clients.last.heard.contains('JOIN #tea'));
      await session.isPasswordUnsaved.until((isUnsaved) => isUnsaved);
      expect(session.problem.value, isNull);
      session.giveUpLogin();
      phone.keyStore.refused = null;
      session.savePasswordAgain();
      await session.isPasswordUnsaved.until((isUnsaved) => !isUnsaved);
      expect(
        (await phone.secrets.read(secret(phone, .oauthToken)))?.reveal(),
        't0ken',
      );
    });
  });

  test('a server cannot give us another account unasked', () async {
    void sayAll(ScriptedClient client) {
      for (final line in [
        'REGISTER SUCCESS mallory :Welcome',
        'VERIFY SUCCESS mallory :Welcome',
        'REGISTER VERIFICATION_REQUIRED mallory :Look at your mail',
        'NOTE SETPASS SUCCESS ada :Done',
      ]) {
        client.say(':irc.test $line');
      }
    }

    final server = await ScriptedServer.start(
      offers: 'sasl=PLAIN draft/account-registration',
      answer: (client, line) {
        if (line.startsWith('JOIN') || line.startsWith('REGISTER')) {
          sayAll(client);
        }
        return answerRegistration(client, line);
      },
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    final account = phone.values.of(Setting.account, server: 'one');
    final session = (await phone.connect())['one']!;
    final told = <AccountUpdate>[];
    session.events.listen(
      (events) => told.addAll(
        events.whereType<ObbyEventAccount>().map((event) => event.update),
      ),
    );
    await session.untilRegistered();
    await soon(() => server.clients.last.heard.contains('JOIN #tea'));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.clients, hasLength(1));
    expect(account.value, isEmpty);
    expect(told, isEmpty);

    session.send(
      const CommandRegister(registration: Registration(password: 'hunter2')),
    );
    final login = base64.encode(utf8.encode('\x00ada\x00hunter2'));
    await soon(() => server.clients.last.heard.contains('AUTHENTICATE $login'));
    await soon(() => server.clients.last.heard.contains('JOIN #tea'));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.clients, hasLength(2));
    expect(account.value, 'ada');
    expect(told, [isA<AccountUpdateRegistered>()]);
  });

  test('the state follows what the server says of our stay', () async {
    final server = await ScriptedServer.start(offers: 'draft/persistence');
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    server.clients.single.say(':irc.test PERSISTENCE STATUS ON ON');
    final state = await session.state.until((it) => it.persistence != null);
    expect(state.persistence!.active, isTrue);
  });

  test('an error in one step does not stop the later ones', () async {
    final server = await ScriptedServer.start(offers: 'sasl=PLAIN');
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    void set<T extends Object>(Setting<T> setting, T value) =>
        phone.values.of(setting, server: 'one').value = value;
    set(Setting.isEnabled, false);
    set(Setting.allowsPlainText, true);
    await phone.savePassword('one', 'hunter2');
    final session = (await phone.connect())['one']!;
    await session.safetyNumber();
    set(Setting.account, 'ada');
    phone.keyStore.isBroken = true;
    final errors = <Object>[];
    runZonedGuarded(session.setUp, (error, _) => errors.add(error));
    await soon(() => errors.isNotEmpty);
    phone.keyStore.isBroken = false;
    session.connect();
    await soon(
      () => server.clients.lastOrNull?.heard.contains('CAP LS 302') ?? false,
    );
    expect(errors, [isStateError]);
  });

  test('a value that could not be read stays, and is read again', () async {
    var isBroken = false;
    var version = 1;
    final live = LiveValue<int?>(
      0,
      () async => isBroken ? throw StateError('broken') : version,
    )..markStale();
    await live.until((it) => it == 1);
    isBroken = true;
    final errors = <Object>[];
    runZonedGuarded(live.markStale, (error, _) => errors.add(error));
    await soon(() => errors.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(live.value, 1);
    isBroken = false;
    version = 2;
    live.markStale();
    await live.until((it) => it == 2);
  });

  test('checks every link when the network changes', () async {
    final servers = [
      await ScriptedServer.start(),
      await ScriptedServer.start(),
    ];
    final phone = await Phone.start();
    for (final (i, server) in servers.indexed) {
      phone.addServer('$i', port: server.port);
    }
    final connections = await phone.connect();
    for (final session in connections.sessions.value) {
      await session.untilRegistered();
    }
    phone.networkChanges.add(null);
    for (final server in servers) {
      await soon(() => server.clients.single.heard.last.startsWith('PING'));
    }
  });

  test('keeps the channels, their keys and their new names', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    final session = (await phone.connect())['one']!;
    final joined = phone.values.of(Setting.joinedChannels, server: 'one');
    await session.untilRegistered();
    phone.keyStore.asked.clear();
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
    for (final name in ['#coffee', '#cacao']) {
      expect(phone.keyStore.asked, everyElement(isNot(contains(name))));
    }
  });

  test('a renamed channel keeps its key, and nobody else gets it', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    final session = (await phone.connect())['one']!;
    var joined = phone.values.of(Setting.joinedChannels, server: 'one');
    await session.untilRegistered();
    session.send(const CommandJoin(channel: '#club', key: 'sesame'));
    await joined.until((names) => names.isNotEmpty);
    server.clients.single.say(':irc.test RENAME #club #lounge :better');
    await joined.until((names) => names.contains('#lounge'));
    session.send(const CommandJoin(channel: '#club'));
    await joined.until((names) => names.length == 2);

    await phone.restart();
    bool asks(String line) => server.clients.last.heard.contains(line);
    await soon(() => asks('JOIN #lounge sesame') && asks('JOIN #club'));
    joined = phone.values.of(Setting.joinedChannels, server: 'one');
    server.clients.last
      ..say(':irc.test RENAME #lounge #den :better')
      ..say(':ada!u@h PART #den');
    await joined.until((names) => names.length == 1);
    await phone.disconnect();
    expect(phone.keyStore.data.keys, everyElement(isNot(contains('#'))));
  });

  test('chats we cannot read do not keep us offline', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    var session = (await phone.connect())['one']!;
    await session.untilRegistered();
    server.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    await session.untilSaved('#tea', (texts) => texts.contains('hello'));
    await phone.disconnect();
    sqlite3.open('${phone.folder.path}/history.db')
      ..execute("UPDATE messages SET message = '{}' WHERE id = 1")
      ..execute("INSERT INTO chats (network, target) VALUES (1, '')")
      ..close();
    session = (await phone.connect())['one']!;
    await session.untilRegistered();
    server.clients.last.say(':bob!u@h PRIVMSG #tea :again');
    await session.untilSaved('#tea', (texts) => texts.contains('again'));
  });

  test('knows how a server compares names, also before we connect', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    expect(foldName(phone.values, 'one', '#Tea[]'), '#tea{}');
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    String folded() => foldName(phone.values, 'one', '#Tea[]');
    await soon(() => folded() == '#tea[]');
    await phone.disconnect();
    expect(folded(), '#tea[]');
  });

  test('says at once that the worker cannot start', () async {
    final phone = await Phone.start();
    sqlite3.open('${phone.folder.path}/history.db')
      ..execute('ALTER TABLE networks RENAME TO gone')
      ..close();
    await expectLater(phone.connect(), throwsA(isA<ConnectionsError>()));
  });

  test('waits for another address when nobody can dial this one', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: 70000);
    final session = (await phone.connect())['one']!;
    await session.problem.until((problem) => problem is BadAddress);
    phone.values.of(Setting.port, server: 'one').value = server.port;
    session.connect();
    await session.untilRegistered();
    expect(session.problem.value, isNull);
  });

  test('the wish for encryption belongs to one host', () async {
    final phone = await Phone.start()
      ..addServer('one', port: 6667);
    void set<T extends Object>(Setting<T> setting, T value) =>
        phone.values.of(setting, server: 'one').value = value;
    final now = DateTime(2030);
    set(Setting.stsHost, 'localhost');
    set(Setting.stsPort, 6697);
    set(Setting.stsUntilMs, now.millisecondsSinceEpoch + 1);
    Endpoint endpoint() => Endpoint.of(phone.values, 'one', now: now);
    expect((endpoint().port, endpoint().isSecure), (6697, true));
    set(Setting.host, 'irc.lan');
    expect((endpoint().port, endpoint().isSecure), (6667, false));
  });

  test('asks for the password when an account is confirmed later', () async {
    final server = await ScriptedServer.start(
      offers: 'sasl=PLAIN draft/account-registration',
      answer: (client, line) {
        if (!line.startsWith('VERIFY')) return false;
        client.say(':irc.test VERIFY SUCCESS ada :Welcome');
        return true;
      },
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.send(const CommandVerify(account: 'ada', code: '123'));
    await session.problem.until((problem) => problem is PasswordMissing);
    expect(phone.values.of(Setting.account, server: 'one').value, 'ada');
  });

  test('stays away once it is turned off, until it is turned on', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    var session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.disconnect();
    await soon(() => server.clients.single.heard.last.startsWith('QUIT'));
    await session.state.until((state) => state.phase == .disconnected);
    phone.networkChanges.add(null);

    session = (await phone.restart())['one']!;
    await session.safetyNumber();
    expect(server.clients, hasLength(1));
    session.connect();
    await session.untilRegistered();
    expect(phone.values.of(Setting.isEnabled, server: 'one').value, isTrue);
  });

  test('gives up a server that is down when it is turned off', () async {
    final server = await ScriptedServer.start();
    await server.stop();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.problem.until((problem) => problem is Unreachable);
    session.disconnect();
    await session.problem.until((problem) => problem == null);
    final back = await ScriptedServer.start(port: server.port);
    // The first retry would come within this time.
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(back.clients, isEmpty);
  });

  group('one engine at a time', () {
    late Phone phone;
    late List<WorkerCall> calls;
    late Session session;

    Future<int> setUpEngine() async {
      calls.clear();
      session.setUp();
      await soon(() => calls.isNotEmpty);
      return (calls.single as SetUp).engine;
    }

    setUp(() async {
      phone = await Phone.start()
        ..addServer('one', port: 1, channels: ['#tea']);
      calls = [];
      session = Session(
        'one',
        (call) => call is SetUp ? calls.add(call) : null,
        values: phone.values,
        secrets: phone.secrets,
        drafts: phone.openDrafts(),
        disk: phone.disk,
        memory: phone.memory,
        gate: phone.gate,
      );
    });

    test('a login step waits until the server or the reader ends it', () async {
      final engine = await setUpEngine();
      session.handle(
        Happened(engine, const [ObbyEventLoginStep(step: LoginStepTotp())]),
      );
      final problem = session.problem.value! as LoginStepNeeded;
      expect(problem.step, isA<LoginStepTotp>());
      session.handle(LinkChanged(engine));
      expect(session.problem.value, isNull);
    });

    test('another address hears nothing of the one before', () async {
      final before = await setUpEngine();
      expect(await setUpEngine(), before);
      phone.values.of(Setting.host, server: 'one').value = 'irc.lan';
      final after = await setUpEngine();
      expect(after, isNot(before));
      session
        ..handle(LinkChanged(before, problem: const Unreachable()))
        ..handle(
          Happened(before, const [
            ObbyEventModelChanged(
              change: ModelChangeChannelJoined(channel: '#there'),
            ),
          ]),
        );
      expect(session.problem.value, isNull);
      expect(phone.values.of(Setting.joinedChannels, server: 'one').value, [
        '#tea',
      ]);
    });

    test(
      'a server that takes back its channel names has the usual ones',
      () async {
        final engine = await setUpEngine();
        final prefixes = phone.values.of(
          Setting.channelPrefixes,
          server: 'one',
        );
        for (final (value, expected) in [('!', '!'), (null, '#&')]) {
          session.handle(
            Happened(engine, [
              ObbyEventIsupportToken(token: 'CHANTYPES', value: value),
            ]),
          );
          expect(prefixes.value, expected);
        }
      },
    );
  });

  test('one chat tells of its topic and not of every message', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea', '#cake']);
    final session = (await phone.connect())['one']!;
    await session.targets.until((targets) => targets.length == 2);
    var changes = 0;
    final tea = session.targetOf('#TEA')..addListener(() => changes++);
    final cake = session.targetOf('#cake');
    expect(tea.value?.name, '#tea');
    await tea.until((it) => it?.memberCount == 2);
    await cake.until((it) => it?.memberCount == 2);
    changes = 0;

    server.clients.single
      ..say(':bob!u@h PRIVMSG #tea :hello')
      ..say(':bob!u@h TOPIC #cake :With cream');
    await cake.until((it) => it?.topic == 'With cream');
    await soon(() => tea.value!.unread == 1);
    expect(changes, 0);

    server.clients.single.say(':bob!u@h TOPIC #tea :Green');
    await tea.until((it) => it?.topic == 'Green');
    expect(changes, 1);
    expect(session.targetOf('#nowhere').value, isNull);
  });

  test('reads only the person who changed', () async {
    var reads = <CaseFolded>[];
    final people = LiveValues<String?>(null, (nick) async {
      reads.add(nick);
      return nick == 'nobody' ? null : 'about $nick';
    });
    for (final nick in ['ada', 'bob', 'nobody']) {
      people[nick].addListener(() {});
    }
    await people['bob'].until((it) => it == 'about bob');
    reads = [];
    people.markStale('ada');
    await soon(() => reads.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(reads, ['ada']);
  });

  test('knows nobody in a channel that we had to leave', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final session = (await phone.connect())['one']!;
    final members = session.membersOf('#tea')..addListener(() {});
    await members.until((members) => members.length == 2);
    server.clients.single.say(':bob!u@h KICK #tea ada :enough');
    await members.until((members) => members.isEmpty);
    session.send(const CommandJoin(channel: '#tea'));
    await members.until((members) => members.length == 2);
  });

  test('reads something large at most once a second', () async {
    var reads = 0;
    final all = LiveValues<int>(0, (_) async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      return ++reads;
    }, areLarge: true);
    addTearDown(all.dispose);
    final watch = Stopwatch()..start();
    final live = all['tea']..addListener(() {});
    await live.until((it) => it == 1);
    for (var i = 0; i < 20; i++) {
      all.markStale('tea');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(reads, lessThanOrEqualTo(1 + watch.elapsed.inSeconds));
    await live.until((it) => it > 1);
  });

  test('drops the values nobody uses, and revives one that is used', () async {
    var version = 1;
    final people = LiveValues<int>(0, (_) async => version);
    void askForMany() =>
        List.generate(1000, (i) => people['stranger$i'], growable: false);

    final kept = people['ada'];
    void listener() {}
    kept.addListener(listener);
    askForMany();
    expect(people.length, lessThan(100));
    expect(people['ada'], same(kept));

    kept.removeListener(listener);
    askForMany();
    version = 2;
    kept.addListener(listener);
    await kept.until((it) => it == 2);
    version = 3;
    people.markStale('ada');
    await kept.until((it) => it == 3);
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
    server.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    await connections['one']!.untilSaved(
      '#tea',
      (texts) => texts.contains('hello'),
    );
  });

  test('says when it cannot save, and when it can again', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final connections = await phone.connect();
    final session = connections['one']!;
    await session.untilRegistered();
    final other = sqlite3.open('${phone.folder.path}/history.db')
      ..execute('PRAGMA busy_timeout = 3000')
      ..execute('''
        CREATE TRIGGER refuse BEFORE INSERT ON messages
        BEGIN SELECT RAISE(ROLLBACK, 'no'); END''');
    addTearDown(other.close);
    server.clients.single.say(':bob!u@h PRIVMSG #tea :one');
    await connections.savingFailure.until((code) => code != null);
    await session.untilSaved('#tea', (texts) => texts.contains('one'));
    other.execute('DROP TRIGGER refuse');
    server.clients.single.say(':bob!u@h PRIVMSG #tea :two');
    await connections.savingFailure.until((code) => code == null);
    expect(await session.texts('#tea'), ['one', 'two']);
  });

  test('says in which chat something else changed', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    final timeline = session.timelineOf('#Tea');
    final changed = timeline.changes.first;
    session.send(
      CommandSend(id: Session.newId(), target: '#tea', text: 'hello'),
    );
    expect((await changed).added, isEmpty);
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
    final order = <String>[];
    for (final session in connections.sessions.value) {
      session.events.expand((events) => events).listen((event) {
        if (event
            case ObbyEventModelChanged(
              change: ModelChangeMessageAdded(
                message: ChatMessage(:final text),
              ),
            )
            when text == 'hello' || text == '9999') {
          order.add(text);
        }
      });
    }

    loud.clients.single
      ..say('x' * 5000000)
      ..say(
        [for (var i = 0; i < 10000; i++) ':bob!u@h PRIVMSG #tea :$i']
            .join('\r\n'),
      );
    calm.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    await connections['loud']!.untilSaved(
      '#tea',
      (texts) => texts.lastOrNull == '9999',
    );
    expect(order, ['hello', '9999']);
    expect(loud.clients, hasLength(1));
  });

  test('a silent server is left after a while', () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(silent.close);
    silent.listen((_) {});
    final phone = await Phone.start()
      ..addServer('one', port: silent.port, isSecure: true);
    final session = (await phone.connect())['one']!;
    await session.problem.until((problem) => problem is Unreachable);
  });

  test('leaves a server and keeps the others', () async {
    final (one, two) = (
      await ScriptedServer.start(
        offers: 'sasl=PLAIN draft/account-registration',
        answer: answerRegistration,
      ),
      await ScriptedServer.start(),
    );
    final phone = await Phone.start()
      ..addServer('one', port: one.port)
      ..addServer('two', port: two.port);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    final connections = await phone.connect();
    await connections['one']!.untilRegistered();
    await connections['two']!.untilRegistered();

    connections['one']!.send(
      const CommandRegister(registration: Registration(password: 'hunter2')),
    );
    final leaving = connections.forget('one');
    phone.networkChanges.add(null);
    expect(connections.sessions.value.map((it) => it.server), ['two']);
    await leaving;
    expect(phone.values.of(Setting.servers).value, ['two']);
    expect(phone.keyStore.data.keys, everyElement(isNot(contains('one'))));
    await soon(() => one.clients.single.heard.last.startsWith('QUIT'));
    connections['two']!.send(const CommandJoin(channel: '#still'));
    await soon(() => two.clients.single.heard.contains('JOIN #still'));
    await soon(
      () => phone.values
          .of(Setting.joinedChannels, server: 'two')
          .value
          .contains('#still'),
    );
    expect(one.clients, hasLength(1));
  });

  group('the history of a guest', () {
    Future<List<String>> textsOf({
      List<String> ownChats = const [],
      bool hasOtherGuest = false,
    }) async {
      final server = await ScriptedServer.start(
        offers: 'sasl=PLAIN',
        answer: answerRegistration,
      );
      final phone = await Phone.start()
        ..addServer('one', port: server.port);
      final guest = networkOf(phone.values, 'one');
      if (hasOtherGuest) phone.addServer('two', port: server.port, nick: 'eve');
      phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
      phone.values.of(Setting.account, server: 'one').value = 'ada';
      await phone.savePassword('one', 'hunter2');
      final account = networkOf(phone.values, 'one');
      final carol = (network: guest, target: 'carol');
      await phone.disk.save([said('saved', at: 1)], chat: carol);
      await phone.memory.save([said('secret', at: 2)], chat: carol);
      for (final chat in ownChats) {
        await phone.disk.save(
          [said('own', at: 3)],
          chat: (network: account, target: chat),
        );
      }
      final session = (await phone.connect())['one']!;
      await session.untilRegistered();
      return await session.texts('carol');
    }

    test('goes to the account, also after the app was stopped', () async {
      expect(await textsOf(), ['saved', 'secret']);
    });

    test('stays away from an account that has one', () async {
      expect(await textsOf(ownChats: ['dave']), isEmpty);
    });

    test('says nothing of who wrote to the account before', () async {
      final asked = <String>[];
      final server = await ScriptedServer.start(
        offers: 'sasl=PLAIN draft/chathistory batch server-time message-tags',
        answer: (client, line) {
          if (answerRegistration(client, line)) return true;
          if (!line.startsWith('CHATHISTORY TARGETS')) return false;
          asked.add(line.split(' ')[2]);
          client
            ..say(':irc.test BATCH +b draft/chathistory-targets')
            ..say(':irc.test BATCH -b');
          return true;
        },
      );
      final phone = await Phone.start()
        ..addServer('one', port: server.port);
      phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
      final guest = networkOf(phone.values, 'one');
      final wroteMs = DateTime.utc(2026, 3).millisecondsSinceEpoch;
      await phone.disk.save(
        [said('saved', at: wroteMs)],
        chat: (network: guest, target: 'carol'),
      );
      await phone.disk.write.saveCaughtUp(guest, wroteMs);
      final session = (await phone.connect())['one']!;
      await soon(() => asked.length == 1);
      session.logIn(account: 'ada', password: 'hunter2', takesHistory: true);
      await soon(() => asked.length == 2);
      await session.untilSaved('carol', (texts) => texts.isNotEmpty);
      expect(asked.map((since) => DateTime.parse(since.split('=').last).year), [
        2026,
        1970,
      ]);
    });

    test('stays with another server of the same guest', () async {
      expect(await textsOf(hasOtherGuest: true), isEmpty);
    });
  });
}
