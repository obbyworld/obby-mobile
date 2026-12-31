import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/net/encryption_limits.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/outbox.dart';
import 'package:obby_mobile/engine/saying.dart';
import 'package:obby_mobile/engine/session.dart';

import '../../tool/leak_chat/canary.dart';
import '../data/net/sample_files.dart';
import 'engine_fixture.dart';
import 'relay_server.dart';
import 'scripted_server.dart';

const _host = 'https://files.example.test';

void main() {
  late Canary canary;
  setUpAll(() async {
    drawFrames();
    canary = await Canary.start();
  });
  tearDownAll(() => canary.stop());

  late ScriptedServer server;
  late Phone phone;
  late Session ada;
  late Session bob;
  late Drafts drafts;

  /// What the host got, by the path that it gave each file.
  late Map<String, ({Uint8List bytes, String about})> uploaded;

  void offerFiles() {
    for (final client in server.clients) {
      client.say(':irc.test 005 ${client.nick} draft/FILEHOST=$_host :are');
    }
  }

  /// Two people who encrypt their chat, on a server with a file host.
  setUp(() async {
    uploaded = {};
    canary
      ..forget()
      ..answer = (request) async {
        final body = BytesBuilder();
        await request.forEach(body.add);
        final path = '/${uploaded.length}.obb';
        uploaded[path] = (
          bytes: body.takeBytes(),
          about: '${request.uri} ${request.headers}',
        );
        request.response
          ..statusCode = HttpStatus.created
          ..headers.set('location', path);
      };
    server = await startRelay();
    phone = await Phone.start()
      ..addServer('one', port: server.port)
      ..addServer('two', port: server.port, nick: 'bob')
      ..gate = Gate(
        cacheDirectory: Directory.systemTemp.createTempSync('gate'),
        network: canary.network,
      );
    phone.values.of(Setting.host, server: 'two').value = '127.0.0.1';
    final connections = await phone.connect();
    (ada, bob) = (connections['one']!, connections['two']!);
    drafts = phone.drafts;
    await ada.untilRegistered();
    await bob.untilRegistered();
    offerFiles();
    await ada.state.until((it) => it.services.openFileHosts.isNotEmpty);
    await ada.encryptWith(bob);
  });

  Future<String> attach(String name, {List<int>? content}) {
    final folder = Directory.systemTemp.createTempSync('picked');
    addTearDown(() => folder.deleteSync(recursive: true));
    return drafts.attach(
      File('${folder.path}/$name')..writeAsBytesSync(content ?? onePixelPng),
    );
  }

  Draft forBob() => drafts.read('one', ada.fold('bob'));

  Future<void> settled() => soon(() => ada.outbox.to('bob').isEmpty);

  /// Waits until texts leave as they are.
  Future<void> untilOpen(Session session, String nick) => session.targets.until(
    (all) => all.every(
      (it) => it.name != nick || it.encryption is EncryptionStateNone,
    ),
  );

  /// Every message that [session] has with [nick].
  Future<List<ChatMessage>> messages(Session session, String nick) async => [
    for (final row in (await session.timelineOf(nick).newest()).messages)
      row.message,
  ];

  /// The files that bob got, with their captions, once there are [count].
  Future<List<(String, EncryptedFile)>> received(int count) async {
    final found = <(String, EncryptedFile)>[];
    await soon(() {
      unawaited(
        messages(bob, 'ada').then((all) {
          found
            ..clear()
            ..addAll([
              for (final ChatMessage(:text, :encryption) in all)
                if (encryption case MessageEncryptionFile(:final file))
                  (text, file),
            ]);
        }),
      );
      return found.length == count;
    });
    return found;
  }

  test(
    'the host gets nothing but bytes, and the reader gets the file',
    () async {
      expect(ada.outbox.sendingTo('bob'), FileSending.offered);
      final picture = await attach('my cat.png');
      final notes = await attach('trip.txt', content: utf8.encode('words'));
      ada.outbox.send(
        'bob',
        Draft(text: 'our secret', attachments: [picture, notes]),
        isKept: false,
      );
      final [first, second] = await received(2);
      expect((first.$1, second.$1), ('our secret', ''));
      expect((first.$2.name, first.$2.mime), ('my cat.png', 'image/png'));
      expect((second.$2.name, second.$2.mime), ('trip.txt', 'text/plain'));
      expect(first.$2.size, onePixelPng.length);
      expect(first.$2.url, '$_host/0.obb');
      expect(
        ObbyClient.decryptFile(
          uploaded['/0.obb']!.bytes,
          first.$2.key,
          first.$2.nonce,
        ),
        onePixelPng,
      );
      for (final (:bytes, :about) in uploaded.values) {
        expect(latin1.decode(bytes), isNot(contains('PNG')));
        expect(about, contains('application/octet-stream'));
        expect(about, matches(RegExp(r"filename\*=UTF-8''[0-9a-f]+\.obb")));
        for (final word in ['my', 'png', 'trip', 'txt', 'image', 'text']) {
          expect(about, isNot(contains(word)));
        }
      }
      await settled();
      expect(forBob().isEmpty, isTrue);
      expect(drafts.fileOf(picture).parent.existsSync(), isFalse);
      expect(phone.hasOnDisk('our secret'), isFalse);
      expect(phone.hasOnDisk(first.$2.key), isFalse);
    },
  );

  test('a file waits for the reader when the chat is open again', () async {
    final answer = canary.answer;
    canary.answer = (request) => Completer<void>().future;
    final picture = await attach('a.png');
    ada.outbox.send(
      'bob',
      Draft(text: 'our secret', attachments: [picture]),
      isKept: false,
    );
    await soon(() => canary.requests.isNotEmpty);
    ada.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionEnd()),
    );
    await settled();
    expect(ada.outbox.problemIn('bob'), OtherFileProblem.encryptionChanged);
    expect(forBob().attachments, [picture]);
    expect(
      drafts.fileOf(picture).parent.listSync(),
      hasLength(1),
      reason: 'the encrypted copy is gone',
    );
    canary.answer = answer;
    await untilOpen(ada, 'bob');
    ada.outbox.send('bob', forBob(), isKept: false);
    await soon(() => uploaded.isNotEmpty);
    expect(uploaded.values.single.bytes, onePixelPng);
  });

  test('what we uploaded in the open is encrypted before it goes', () async {
    ada.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionEnd()),
    );
    await untilOpen(ada, 'bob');
    final answer = canary.answer;
    canary.answer = (request) =>
        uploaded.isEmpty ? answer(request) : Completer<void>().future;
    ada.outbox.send(
      'bob',
      Draft(attachments: [await attach('a.png'), await attach('b.png')]),
      isKept: false,
    );
    await soon(() => canary.requests.length == 2);
    ada.outbox.cancel(ada.outbox.to('bob').single);
    await settled();
    await soon(() => bob.outbox.sendingTo('ada') == FileSending.notEncrypted);
    ada.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await ada.untilEncryption<EncryptionStateEstablished>('bob');
    canary.answer = answer;
    ada.outbox.send('bob', forBob(), isKept: false);
    await received(2);
    expect(uploaded, hasLength(3));
    expect(uploaded['/0.obb']!.bytes, onePixelPng);
    expect(uploaded['/1.obb']!.bytes, isNot(onePixelPng));
  });

  test('nothing leaves once the reader ended the encryption', () async {
    bob.send(
      const CommandEncryption(nick: 'ada', action: EncryptionActionEnd()),
    );
    await soon(() => ada.outbox.sendingTo('bob') == FileSending.notEncrypted);
    final picture = await attach('a.png');
    ada.outbox.send('bob', Draft(attachments: [picture]), isKept: false);
    await settled();
    expect(ada.outbox.problemIn('bob'), isA<NoFilesHere>());
    expect(forBob().attachments, [picture]);
    expect(canary.requests, isEmpty);
  });

  test(
    'a file that was sent to a broken lock never leaves in the open',
    () async {
      final answer = canary.answer;
      final isFree = Completer<void>();
      canary.answer = (request) => isFree.future.then((_) => answer(request));
      ada.outbox.send(
        'carol',
        Draft(attachments: [await attach('open.png')]),
        isKept: false,
      );
      await soon(() => canary.requests.isNotEmpty);
      bob.send(
        const CommandEncryption(nick: 'ada', action: EncryptionActionEnd()),
      );
      await soon(() => ada.outbox.sendingTo('bob') == FileSending.notEncrypted);
      ada.outbox.send(
        'bob',
        Draft(text: 'our secret', attachments: [await attach('my cat.png')]),
        isKept: false,
      );
      ada.send(
        const CommandEncryption(nick: 'bob', action: EncryptionActionEnd()),
      );
      await untilOpen(ada, 'bob');
      isFree.complete();
      await soon(() => ada.outbox.to('carol').isEmpty);
      await settled();
      expect(uploaded, hasLength(1));
      expect(ada.outbox.problemIn('bob'), isA<NoFilesHere>());
      expect(forBob().text, 'our secret');
      expect(
        server.clients.expand((it) => it.heard),
        isNot(contains(contains('our secret'))),
      );
    },
  );

  test('a host that refuses encrypted files still gets open ones', () async {
    canary.answer = (request) => request.response.statusCode = 415;
    ada.outbox.send(
      'bob',
      Draft(attachments: [await attach('a.png')]),
      isKept: false,
    );
    await settled();
    expect(ada.outbox.problemIn('bob'), isA<UploadFailed>());
    expect(ada.outbox.mayTake('bob', 'aac'), isFalse);
    expect(ada.outbox.mayTake('carol', 'png'), isTrue);
  });

  test('a file that waits goes out when they encrypt again', () async {
    final answer = canary.answer;
    final isFree = Completer<void>();
    canary.answer = (request) => isFree.future.then((_) => answer(request));
    ada.outbox
      ..send(
        'carol',
        Draft(attachments: [await attach('open.png')]),
        isKept: false,
      )
      ..send(
        'bob',
        Draft(text: 'our secret', attachments: [await attach('my cat.png')]),
        isKept: false,
      );
    await soon(() => canary.requests.isNotEmpty);
    bob.send(
      const CommandEncryption(nick: 'ada', action: EncryptionActionEnd()),
    );
    await soon(() => ada.outbox.sendingTo('bob') == FileSending.notEncrypted);
    bob.send(
      const CommandEncryption(nick: 'ada', action: EncryptionActionStart()),
    );
    await soon(() => ada.outbox.sendingTo('bob') == FileSending.offered);
    isFree.complete();
    final [(text, file)] = await received(1);
    expect((text, file.name), ('our secret', 'my cat.png'));
    expect(uploaded['/1.obb']!.bytes, isNot(onePixelPng));
  });

  test('a file stays private when the lock ends just before it goes', () async {
    final picture = await attach('a.png');
    ada.outbox.send('bob', Draft(attachments: [picture]), isKept: false);
    final [(_, file)] = await received(1);
    await settled();
    ada.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionEnd()),
    );
    await untilOpen(ada, 'bob');
    final late = Saying(ada)
        .say('bob', 'our secret', answered: null, file: file);
    expect(late.encryptedOnly, isTrue);
    ada.send(late);
    PendingSend? failed;
    await soon(() {
      unawaited(
        ada.timelineOf('bob').sends().then((all) => failed = all.singleOrNull),
      );
      return failed?.failure != null;
    });
    expect(failed!.failure, contains('not_encrypted'));
    expect(failed!.isPrivate, isTrue);
    expect(
      server.clients.expand((it) => it.heard),
      isNot(contains(contains('our secret'))),
    );
    expect(phone.hasOnDisk('our secret'), isFalse);
  });

  test('an encrypted file goes on after the connection was lost', () async {
    final answer = canary.answer;
    final isBack = Completer<void>();
    canary.answer = (request) => isBack.future.then((_) => answer(request));
    ada.outbox.send(
      'bob',
      Draft(attachments: [await attach('a.png')]),
      isKept: false,
    );
    await soon(() => canary.requests.isNotEmpty);
    await server.clients.singleWhere((it) => it.nick == 'ada').hangUp();
    await ada.state.until((it) => it.phase != .registered);
    await ada.untilRegistered();
    offerFiles();
    isBack.complete();
    await received(1);
    expect(uploaded, hasLength(1));
  });

  test('a file that is too large to encrypt stays in the draft', () async {
    final notes = await attach(
      'notes.txt',
      content: Uint8List(mostEncryptedBytes + 1)..fillRange(0, 9, 0x61),
    );
    ada.outbox.send('bob', Draft(attachments: [notes]), isKept: false);
    await settled();
    expect(ada.outbox.problemIn('bob'), OtherFileProblem.tooLargeToEncrypt);
    expect(forBob().attachments, [notes]);
    expect(canary.requests, isEmpty);
  });
}
