import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:obby_mobile/engine/session.dart';

import 'engine_fixture.dart';
import 'relay_server.dart';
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

void main() {
  setUpAll(drawFrames);

  test(
    'an encrypted chat goes on after a restart and stays off the disk',
    () async {
      final server = await startRelay();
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
      expect(await ada.isKept('Bob'), isFalse);
      expect(await ada.texts('bob'), ['in the open', 'the first secret']);
      final number = await ada.safetyNumber();
      final chat = await bob.untilEncryption<EncryptionStateEstablished>('ada');
      expect(chat.safetyNumber, number);

      connections = await phone.restart();
      (ada, bob) = (connections['one']!, connections['two']!);
      await ada.untilRegistered();
      await bob.untilRegistered();
      await ada.untilEncryption<EncryptionStateStopped>('bob');
      expect(await ada.isKept('bob'), isFalse);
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
    final server = await startRelay();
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
      expect(await session.isKept(nick), isFalse);
    }

    phone.keyStore.isLocked = false;
    phone.networkChanges.add(null);
    await session.keys.until((keys) => keys == .ready);
    await session.untilEncryption<EncryptionStateStopped>('bob');
    expect(await session.say('carol', 'hello carol'), isNull);
    expect(await session.say('bob', 'only for bob'), _withheld(.notReady));
    expect(await session.isKept('carol'), isTrue);
    expect(await session.isKept('bob'), isFalse);

    expect(server.clients, hasLength(1));
    expect(server.clients.single.heard.join(), isNot(contains('only for')));
    await phone.disconnect();
    expect(phone.hasOnDisk('hello carol'), isTrue);
    expect(phone.hasOnDisk('only for'), isFalse);
  });

  test('what may be secret stays off the disk, however it is sent', () async {
    final server = await startRelay();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    await phone.secrets.save(_keysId, _knowsBob);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.untilEncryption<EncryptionStateStopped>('bob');
    for (final target in [
      'BOB',
      'bob!u@h',
      'bob@irc.test',
      'carol,bob',
      'NickServ',
      'NickServ@services.example.org',
      '',
    ]) {
      expect(await session.isKept(target), isFalse, reason: target);
      session.send(
        CommandSend(id: Session.newId(), target: target, text: 'secret'),
      );
    }
    expect(await session.say('carol', 'in the open'), isNull);
    await phone.disconnect();
    expect(phone.hasOnDisk('in the open'), isTrue);
    expect(phone.hasOnDisk('secret'), isFalse);
  });

  test('damaged keys wait for the reader to start over', () async {
    final server = await startRelay();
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
    final server = await startRelay();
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

  test('stores the next keys after one went wrong', () async {
    final phone = await Phone.start()
      ..addServer('one', port: 6667);
    final keys = EncryptionKeys('one', phone.values, phone.secrets);
    SavedKeys saved(String peer) => SavedKeys(
      version: 1,
      peers: [SavedPeer(nick: peer, verified: false, encrypted: true)],
    );
    phone.keyStore.isBroken = true;
    final errors = <Object>[];
    runZonedGuarded(
      () => keys.change(saved('bob')),
      (error, _) => errors.add(error),
    );
    await soon(() => errors.isNotEmpty);
    phone.keyStore.isBroken = false;
    keys.change(saved('carol'));
    await keys.close();
    expect((await phone.secrets.read(_keysId))!.reveal(), contains('carol'));
    expect(phone.keysAreChanging, isFalse);
  });

  test(
    'nothing is encrypted while the disk cannot take a note of it',
    () async {
      final server = await startRelay();
      final phone = await Phone.start()
        ..addServer('one', port: server.port);
      var session = (await phone.connect())['one']!;
      await session.untilRegistered();
      await session.keys.until((keys) => keys == .ready);
      final requests = session.encryptionRequests;
      Future<void> untilRefused(String nick) =>
          requests.until((all) => all[nick]?.isRefused ?? false);
      await phone.values.file.save();
      phone.fillDisk();
      session
        ..send(
          const CommandEncryption(nick: 'Bob', action: EncryptionActionStart()),
        )
        ..send(const CommandResetEncryptionIdentity(), chat: 'carol');
      expect(requests.value.keys, {'bob', 'carol'});
      await untilRefused('bob');
      await untilRefused('carol');
      session.giveUpEncrypting('carol');
      expect(requests.value.keys, {'bob'});
      expect(session.keys.value, KeysStatus.ready);
      expect(await session.safetyNumber(), isNull);
      expect(server.clients.single.heard.join(), isNot(contains('TAGMSG')));

      server.clients.single.say(':bob!u@h NICK rob');
      await untilRefused('rob');
      expect(requests.value.keys, {'rob'});
      session.encryptAgain('rob');
      expect(requests.value['rob']!.isRefused, isFalse);
      await untilRefused('rob');

      phone.emptyDisk();
      session.encryptAgain('rob');
      await session.untilEncryption<EncryptionStateNegotiating>('rob');
      await requests.until((all) => all.isEmpty);
      await soon(() => !phone.keysAreChanging);
      session = (await phone.restart())['one']!;
      await session.untilEncryption<EncryptionStateStopped>('rob');
    },
  );

  test('lost keys stay lost while the disk refuses new ones', () async {
    final server = await startRelay();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.keysMark, server: 'one').value = 'changing';
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.keys.until((keys) => keys == .lost);
    await phone.values.file.save();
    phone.fillDisk();
    session.send(const CommandResetEncryptionIdentity(), chat: 'bob');
    await session.encryptionRequests.until(
      (all) => all['bob']?.isRefused ?? false,
    );
    expect(session.keys.value, KeysStatus.lost);
    phone.emptyDisk();
    session.encryptAgain('bob');
    await session.keys.until((keys) => keys == .ready);
  });

  test('a stop of the app never brings plain text back', () async {
    final server = await startRelay();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    var session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await session.untilEncryption<EncryptionStateNegotiating>('bob');
    await soon(() => !phone.keysAreChanging);
    final stored = (await phone.secrets.read(_keysId))!;

    Future<KeysStatus> statusAfter(String marked) async {
      await phone.disconnect();
      phone.values.of(Setting.keysMark, server: 'one').value = marked;
      session = (await phone.restart())['one']!;
      await session.untilRegistered();
      return await session.keys.until((keys) => keys != .loading);
    }

    // It stopped after the keys were stored, and before that.
    final hash = '${sha256.convert(utf8.encode(stored.reveal()))}';
    expect(await statusAfter(hash), KeysStatus.ready);
    expect(phone.keysAreChanging, isFalse);
    for (final marked in ['changing', 'of other keys']) {
      expect(await statusAfter(marked), KeysStatus.lost);
      expect(await session.say('bob', 'secret'), _withheld(.keysUnavailable));
    }
  });

  test('a command that changes no key leaves no mark', () async {
    final server = await startRelay();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    final refused = session.events.firstWhere(
      (events) => events.any((event) => event is ObbyEventCommandRefused),
    );
    session.send(
      const CommandEncryption(nick: '#tea', action: EncryptionActionStart()),
    );
    await refused;
    await soon(() => !phone.keysAreChanging);
  });

  test('stored keys that are out of date are not used', () async {
    final server = await startRelay();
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
    final server = await startRelay();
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
    server.clients.single.say(':carol!u@h PRIVMSG ada :before');
    await session.untilSaved('carol', (texts) => texts.contains('before'));
    server.clients.single.say(':NickServ!u@h PRIVMSG ada :a code');
    await session.untilSaved('nickserv', (texts) => texts.isNotEmpty);
    await session.keys.until((keys) => keys == .ready);
    // The newest keys count, also when the key store refused them.
    phone.keyStore.isLocked = true;
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await session.keys.until((keys) => keys == .notSaved);
    phone.keyStore.isLocked = false;
    final registered = session.events.firstWhere(
      (events) => events.any((event) => event is ObbyEventRegistered),
    );
    session.send(
      const CommandRegister(registration: Registration(password: 'hunter2')),
    );
    await registered;
    expect(phone.values.of(Setting.account, server: 'one').value, 'ada');
    await session.untilEncryption<EncryptionStateStopped>('bob');
    server.clients.last.say(':carol!u@h PRIVMSG ada :after');
    await session.untilSaved('carol', (texts) => texts.contains('after'));
    // What carol said while we connected again may be missing in between.
    final window = await session.timelineOf('carol').newest();
    final gap = (window.older as MissingHere).gap;
    final past = await session
        .timelineOf('carol')
        .before(ChatTimeline.pastGap(gap));
    expect(past.messages.single.message.text, 'before');
    expect(await session.texts('nickserv'), ['a code']);
  });
}
