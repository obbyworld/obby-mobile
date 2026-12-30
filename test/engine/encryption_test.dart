import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import 'engine_fixture.dart';
import 'scripted_server.dart';

const _keysId = SecretId('one', .encryptionKeys);

/// We encrypted with bob before.
final _knowsBob = Secret(
  jsonEncode(
    const SavedKeys(
      version: 1,
      peers: [SavedPeer(nick: 'bob', verified: false, encrypted: true)],
    ).toJson(),
  ),
);

Matcher _withheld(WithheldReason reason) => isA<SendFailureWithheld>().having(
  (failure) => failure.reason,
  'reason',
  reason,
);

final _message = RegExp(r'^(?:@(\S+) )?((?:PRIVMSG|TAGMSG) (\S+).*)$');

Future<ScriptedServer> _startServer() async {
  late final ScriptedServer server;
  var sent = 0;
  return server = await ScriptedServer.start(
    offers: 'message-tags echo-message',
    answer: (client, line) {
      final match = _message.firstMatch(line);
      if (match == null) return false;
      final tags = 'msgid=${sent++};${match[1] ?? ''}';
      final reader = server.clients
          .where((other) => other.nick == match[3])
          .lastOrNull;
      for (final other in {client, ?reader}) {
        other.say('@$tags :${client.nick}!u@h ${match[2]}');
      }
      return true;
    },
  );
}

void main() {
  setUpAll(drawFrames);

  test(
    'an encrypted chat goes on after a restart and stays off the disk',
    () async {
      final server = await _startServer();
      final phone = await Phone.start()
        ..addServer('one', port: server.port)
        ..addServer('two', port: server.port, nick: 'bob');
      // Another address, so that each has a history of its own.
      phone.values.of(Setting.host, server: 'two').value = '127.0.0.1';
      var connections = await phone.connect();
      var (ada, bob) = (connections['one']!, connections['two']!);
      await ada.untilRegistered();
      await bob.untilRegistered();
      expect(await ada.say('bob', 'in the open'), isNull);
      await ada.untilSaved('bob', (texts) => texts.contains('in the open'));

      await ada.encryptWith(bob);
      expect(await ada.say('bob', 'the first secret'), isNull);
      await bob.untilSaved(
        'ada',
        (texts) => texts.lastOrNull == 'the first secret',
      );
      expect(ada.keepingOf('Bob'), Keeping.never);
      final number = await ada.safetyNumber();
      expect(number, bob.encryption.value['ada']!.safetyNumber);

      connections = await phone.restart();
      (ada, bob) = (connections['one']!, connections['two']!);
      await ada.untilRegistered();
      await bob.untilRegistered();
      await ada.untilEncryption<EncryptionStateStopped>('bob');
      expect(ada.keepingOf('bob'), Keeping.never);
      expect(await ada.safetyNumber(), number);
      // The first message only offers a new session.
      expect(await ada.say('bob', 'too early'), _withheld(.notReady));
      await ada.untilEncryption<EncryptionStateEstablished>('bob');
      expect(await ada.say('bob', 'the second secret'), isNull);
      await bob.untilSaved(
        'ada',
        (texts) => texts.lastOrNull == 'the second secret',
      );

      await phone.disconnect();
      expect(phone.hasOnDisk('in the open'), isTrue);
      for (final secret in ['the first', 'too early', 'the second']) {
        expect(phone.hasOnDisk(secret), isFalse, reason: secret);
      }
      final heard = server.clients.expand((client) => client.heard).join();
      expect(heard, contains('in the open'));
      expect(heard, isNot(contains('secret')));
      expect(heard, isNot(contains('too early')));
    },
  );

  test('without the stored keys only private messages wait', () async {
    final server = await _startServer();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    await phone.secrets.save(_keysId, _knowsBob);
    phone.keyStore.isLocked = true;
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    expect(session.keys.value, KeysStatus.unavailable);

    expect(await session.say('#tea', 'hello all'), isNull);
    await session.untilSaved('#tea', (texts) => texts.contains('hello all'));
    for (final nick in ['bob', 'carol']) {
      expect(
        await session.say(nick, 'only for $nick'),
        _withheld(.keysUnavailable),
      );
      expect(session.keepingOf(nick), Keeping.historyOff);
    }

    phone.keyStore.isLocked = false;
    phone.networkChanges.add(null);
    await session.keys.until((keys) => keys == .ready);
    await session.untilEncryption<EncryptionStateStopped>('bob');
    expect(await session.say('carol', 'hello carol'), isNull);
    expect(await session.say('bob', 'only for bob'), _withheld(.notReady));
    expect(session.keepingOf('carol'), Keeping.saved);
    expect(session.keepingOf('bob'), Keeping.never);

    expect(server.clients, hasLength(1));
    expect(server.clients.single.heard.join(), isNot(contains('only for')));
    await phone.disconnect();
    expect(phone.hasOnDisk('hello carol'), isTrue);
    expect(phone.hasOnDisk('only for'), isFalse);
  });

  test('damaged keys wait for the reader to start over', () async {
    final server = await _startServer();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    await phone.secrets.save(_keysId, const Secret('half a fi'));
    final session = (await phone.connect())['one']!;
    await session.keys.until((keys) => keys == .damaged);
    await session.untilRegistered();
    expect((await phone.secrets.read(_keysId))!.reveal(), 'half a fi');

    session.send(const CommandResetEncryptionIdentity());
    await session.keys.until((keys) => keys == .ready);
    expect(await session.say('bob', 'hello'), isNull);
    await (await phone.restart())['one']!.keys.until((keys) => keys == .ready);
  });

  test('says when it cannot store the keys, and tries again', () async {
    final server = await _startServer();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.keys.until((keys) => keys == .ready);

    phone.keyStore.isLocked = true;
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await session.keys.until((keys) => keys == .notSaved);
    await session.untilEncryption<EncryptionStateNegotiating>('bob');

    // Another address gets a new engine, which must not start from older keys.
    phone.values.of(Setting.host, server: 'one').value = '127.0.0.1';
    session.connect();
    await soon(() => server.clients.length == 2);
    await session.untilEncryption<EncryptionStateStopped>('bob');
    expect(session.keys.value, KeysStatus.notSaved);

    phone.keyStore.isLocked = false;
    phone.networkChanges.add(null);
    await session.keys.until((keys) => keys == .ready);
    expect((await phone.secrets.read(_keysId))!.reveal(), contains('bob'));
    expect(phone.keysAreChanging, isFalse);
  });

  test('stored keys that are out of date are not used', () async {
    final server = await _startServer();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    var session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.keys.until((keys) => keys == .ready);
    phone.keyStore.isLocked = true;
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await session.keys.until((keys) => keys == .notSaved);

    phone.keyStore.isLocked = false;
    session = (await phone.restart())['one']!;
    await session.untilRegistered();
    expect(session.keys.value, KeysStatus.lost);
    expect(
      await session.say('bob', 'only for bob'),
      _withheld(.keysUnavailable),
    );

    session.send(const CommandResetEncryptionIdentity());
    await session.keys.until((keys) => keys == .ready);
    expect(phone.keysAreChanging, isFalse);
  });

  test('a change of the keys just before we leave is stored', () async {
    final server = await _startServer();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await phone.disconnect();
    expect((await phone.secrets.read(_keysId))!.reveal(), contains('bob'));
  });

  test('somebody who logs in to an account keeps the keys', () async {
    final server = await ScriptedServer.start(
      offers: 'sasl=PLAIN message-tags',
      answer: answerRegistration,
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    await phone.secrets.save(_keysId, _knowsBob);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await phone.savePassword('one', 'hunter2');
    phone.values.of(Setting.account, server: 'one').value = 'ada';
    final registered = session.events.firstWhere(
      (events) => events.any((event) => event is ObbyEventRegistered),
    );
    session.connect();
    await registered;
    expect(await session.say('bob', 'only for bob'), _withheld(.notReady));
  });

  test('a new account goes on with the keys of the guest', () async {
    final server = await ScriptedServer.start(
      offers: 'sasl=PLAIN draft/account-registration message-tags',
      answer: answerRegistration,
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.allowsPlainText, server: 'one').value = true;
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.keys.until((keys) => keys == .ready);
    // The newest keys count, also when the key store refused them.
    phone.keyStore.isLocked = true;
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await session.keys.until((keys) => keys == .notSaved);
    phone.keyStore.isLocked = false;
    session.send(
      const CommandRegister(registration: Registration(password: 'hunter2')),
    );
    await phone.values
        .of(Setting.account, server: 'one')
        .until((account) => account == 'ada');
    await soon(() => server.clients.length == 2);
    await session.untilRegistered();
    await session.untilEncryption<EncryptionStateStopped>('bob');
  });
}
