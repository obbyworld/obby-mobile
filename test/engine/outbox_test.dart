import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/outbox.dart';
import 'package:obby_mobile/engine/session.dart';

import '../../tool/leak_chat/canary.dart';
import '../data/net/sample_files.dart';
import 'engine_fixture.dart';
import 'scripted_server.dart';

const _files = 'https://files.example.test';

final _ourKeys = SavedIdentity(
  agreementKey: base64Encode(List.filled(32, 1)),
  signingKey: base64Encode(List.filled(32, 2)),
);

void main() {
  late Canary canary;
  setUpAll(() async {
    drawFrames();
    canary = await Canary.start();
  });
  tearDownAll(() => canary.stop());

  late ScriptedServer server;
  late Phone phone;
  late Connections connections;
  late Session session;
  late Drafts drafts;

  /// The files that the host has, by the path that it gave each.
  late Map<String, String> uploaded;
  late int tokens;

  /// Plays a server with a file host. It gives [onToken] when somebody asks for
  /// a token, or a new one each time.
  Future<void> start({
    String host = 'obby.world/FILEHOST=$_files',
    bool isLoggedIn = true,
    bool isSecure = true,
    bool keysAreLost = false,
    List<String> encryptsWith = const [],
    String? onToken,
  }) async {
    tokens = 0;
    server = await ScriptedServer.start(
      identity: isSecure ? newIdentity() : null,
      offers: 'message-tags batch draft/authtoken',
      answer: (client, line) {
        if (line == 'CAP END') {
          scheduleMicrotask(() {
            client.say(':irc.test 005 ada $host :are supported');
            if (isLoggedIn) client.say(':irc.test 900 ada ada!u@h ada :Hello');
          });
        }
        if (!line.contains('TOKEN GENERATE')) return false;
        client.say(
          onToken ??
              ':irc.test TOKEN GENERATE FILEHOST $_files :token${tokens++}',
        );
        return true;
      },
    );
    phone = await Phone.start()
      ..addServer(
        'one',
        port: server.port,
        isSecure: isSecure,
        channels: ['#tea'],
      );
    phone.gate = Gate(
      cacheDirectory: Directory('${phone.folder.path}/media'),
      network: canary.network,
    );
    if (keysAreLost) {
      phone.values.of(Setting.keysMark, server: 'one').value = 'changing';
    }
    // One person had all these names.
    final peers = [
      for (final nick in encryptsWith)
        SavedPeer(
          nick: nick,
          safetyNumber: List.filled(8, 'ABCD').join(' '),
          verified: false,
          encrypted: true,
        ),
    ];
    if (peers.isNotEmpty) {
      await phone.secrets.save(
        const SecretId('one', .encryptionKeys),
        Secret(
          jsonEncode(
            SavedKeys(version: 1, identity: _ourKeys, peers: peers).toJson(),
          ),
        ),
      );
    }
    connections = await phone.connect();
    session = connections['one']!;
    drafts = phone.drafts;
    await session.enter();
    await session.targets.until(
      (targets) => targets.any((it) => it.memberCount > 0),
    );
    await session.state.until(
      (state) =>
          (state.services.fileHost != null ||
              state.services.openFileHosts.isNotEmpty) &&
          (state.me.account != null) == isLoggedIn,
    );
  }

  setUp(() {
    uploaded = {};
    canary
      ..forget()
      ..answer = (request) async {
        if (request.uri.path == '/upload/info') {
          request.response.write('{}');
          return;
        }
        final body = BytesBuilder();
        await request.forEach(body.add);
        final path = '/uploads/${uploaded.length}';
        uploaded[path] = latin1.decode(body.takeBytes());
        request.response
          ..statusCode = 201
          ..headers.set('location', path)
          ..write(jsonEncode({'saved_url': path}));
      };
  });

  Future<String> attach(String name, {List<int>? content}) {
    final folder = Directory.systemTemp.createTempSync('picked');
    addTearDown(() => folder.deleteSync(recursive: true));
    return drafts.attach(
      File('${folder.path}/$name')..writeAsBytesSync(content ?? onePixelPng),
    );
  }

  Iterable<String> heard() => server.clients
      .expand((client) => client.heard)
      .where((line) => line.contains('PRIVMSG'));

  Future<void> settled() => soon(() => session.outbox.to('#tea').isEmpty);

  Draft inTea() => drafts.read('one', session.fold('#tea'));

  test('a message goes out after its files, with their addresses', () async {
    await start();
    expect(session.outbox.sendingTo('#tea'), FileSending.offered);
    final files = [await attach('a.png'), await attach('b.png')];
    session.outbox.send(
      '#tea',
      Draft(
        text: 'look',
        answered: (msgid: 'm1', readers: null, isWhisper: false),
        attachments: files,
      ),
      isKept: true,
    );
    expect(session.outbox.to('#TEA').single.names, ['a.png', 'b.png']);
    await soon(() => heard().isNotEmpty);
    expect(
      heard().single,
      endsWith('PRIVMSG #tea :look $_files/uploads/0 $_files/uploads/1'),
    );
    expect(heard().single, contains('reply=m1'));
    await settled();
    expect(uploaded['/uploads/1'], contains('filename="b.png"'));
    expect(tokens, 2);
    expect(files.any((it) => drafts.fileOf(it).existsSync()), isFalse);
    expect(inTea().isEmpty, isTrue);
  });

  test('a host without a login never makes us ask for a token', () async {
    await start(
      host: 'draft/FILEHOST=https://open.example.test/put',
      isLoggedIn: false,
    );
    expect(session.outbox.sendingTo('#tea'), FileSending.offered);
    session.outbox.send(
      '#tea',
      Draft(attachments: [await attach('a.png')]),
      isKept: true,
    );
    await soon(() => heard().isNotEmpty);
    expect(heard().single, endsWith(' https://open.example.test/uploads/0'));
    expect(tokens, 0);
  });

  test('a guest has to log in first', () async {
    await start(isLoggedIn: false);
    expect(session.outbox.sendingTo('#tea'), FileSending.needsLogin);
  });

  test('a plain connection offers no upload with a token', () async {
    await start(isSecure: false);
    expect(session.outbox.sendingTo('#tea'), FileSending.notOffered);
  });

  test('all of it comes back, and the next try sends only the rest', () async {
    await start();
    final answer = canary.answer;
    canary.answer = (request) async {
      if (uploaded.isEmpty) return await answer(request);
      request.response.statusCode = 503;
    };
    final draft = Draft(
      text: 'look',
      attachments: [await attach('a.png'), await attach('b.png')],
    );
    session.outbox.send('#tea', draft, isKept: true);
    drafts.hold('one', '#tea', const Draft(text: 'typed since'));
    await settled();
    expect(
      session.outbox.problemIn('#tea'),
      isA<UploadFailed>().having(
        (it) => it.failure,
        'failure',
        UploadFailure.unreachable,
      ),
    );
    expect(inTea().text, 'look\ntyped since');
    expect(inTea().attachments, draft.attachments);
    expect(heard(), isEmpty);

    canary.answer = answer;
    session.outbox.send('#tea', draft, isKept: true);
    expect(session.outbox.problemIn('#tea'), isNull);
    await soon(() => heard().isNotEmpty);
    expect(uploaded.values.where((it) => it.contains('a.png')), hasLength(1));
    expect(heard().single, contains('/uploads/0 $_files/uploads/1'));
  });

  test('what the host refused is not offered again', () async {
    await start();
    final answer = canary.answer;
    canary.answer = (request) async {
      if (request.uri.path != '/upload') return await answer(request);
      request.response.statusCode = 415;
    };
    final draft = Draft(attachments: [await attach('a.png')]);
    session.outbox.send('#tea', draft, isKept: true);
    await settled();
    expect(
      session.outbox.problemIn('#tea'),
      isA<UploadFailed>().having(
        (it) => it.failure,
        'failure',
        UploadFailure.wrongType,
      ),
    );
    expect(session.outbox.mayTake('#tea', 'png'), isFalse);
    expect(session.outbox.mayTake('#tea', 'aac'), isTrue);
  });

  test('the reader takes it back while it uploads', () async {
    await start();
    canary.answer = (request) => Completer<void>().future;
    final draft = Draft(text: 'look', attachments: [await attach('a.png')]);
    session.outbox.send('#tea', draft, isKept: true);
    await soon(() => canary.requests.any((it) => it.path == '/upload'));
    session.outbox.cancel(session.outbox.to('#tea').single);
    await settled();
    expect(session.outbox.problemIn('#tea'), isNull);
    expect(inTea().text, 'look');
    expect(drafts.fileOf(inTea().attachments.single).existsSync(), isTrue);
    expect(heard(), isEmpty);
  });

  for (final (what, token) in [
    ('no account', ':irc.test FAIL TOKEN ACCOUNT_REQUIRED :Log in first'),
    (
      'a token for another host',
      ':irc.test TOKEN GENERATE FILEHOST https://other.example.test :stray',
    ),
    (
      'a token for another service',
      ':irc.test TOKEN GENERATE VOICE $_files :stray',
    ),
  ]) {
    test('$what sends no file', () async {
      await start(onToken: token);
      session.outbox.send(
        '#tea',
        Draft(attachments: [await attach('a.png')]),
        isKept: true,
      );
      await settled();
      expect(session.outbox.problemIn('#tea'), isA<UploadFailed>());
      expect(uploaded, isEmpty);
      expect(canary.requests.map((it) => it.path), ['/upload/info']);
      expect(inTea().attachments, hasLength(1));
    });
  }

  test('the host says beforehand what it does not take', () async {
    await start();
    // Players of MP4 do not know this sound.
    final sowt = File('test/data/media/samples/film.mov').readAsBytesSync();
    sowt.setAll(latin1.decode(sowt).indexOf('mp4a'), 'sowt'.codeUnits);
    canary.answer = (request) => request.response.write(
      '{"max_size": 100, '
      '"allowed_extensions": [".png", ".gif", ".mp4", ".xyz"]}',
    );
    final (small, large, text, film) = (
      await attach('a.png'),
      await attach('b.gif', content: gif(1, 1, frames: 9)),
      await attach('c.txt', content: utf8.encode('words')),
      await attach('d.mov', content: sowt),
    );
    expect(await session.outbox.check('#tea', [small]), isNull);
    expect(
      await session.outbox.check('#tea', [small, large]),
      isA<FileTooLarge>().having((it) => it.mostBytes, 'most', 100),
    );
    expect(
      await session.outbox.check('#tea', [text]),
      isA<FileTypeRefused>().having((it) => it.taken, 'taken', {
        MediaKind.image,
        MediaKind.video,
      }),
    );
    expect(
      await session.outbox.check('#tea', [film]),
      isA<FileFormatRefused>().having((it) => it.ending, 'ending', 'mov'),
    );
    expect(session.outbox.mayTake('#tea', 'aac'), isTrue);
    expect(
      await session.outbox.checkEnding('#tea', 'aac'),
      isA<FileTypeRefused>(),
    );
    expect(session.outbox.mayTake('#tea', 'aac'), isFalse);
    expect(await session.outbox.checkEnding('#tea', 'png'), isNull);
    expect(session.outbox.mayTake('#tea', 'png'), isTrue);
  });

  test('an address on another host waits for the reader', () async {
    await start(
      host: 'draft/FILEHOST=https://open.example.test/put',
      isLoggedIn: false,
    );
    canary.answer = (request) async {
      await request.drain<void>();
      request.response
        ..statusCode = 201
        ..headers.set('location', 'https://other.example.test/1');
    };
    final file = await attach('a.png');
    session.outbox.send(
      '#tea',
      Draft(text: 'look', attachments: [file]),
      isKept: true,
    );
    await settled();
    expect(session.outbox.problemIn('#tea'), OtherFileProblem.elsewhere);
    expect(inTea().text, 'look https://other.example.test/1');
    expect(inTea().attachments, isEmpty);
    expect(heard(), isEmpty);
    await phone.restart();
    drafts = phone.drafts;
    expect(inTea().text, 'look https://other.example.test/1');
  });

  test('the link drops, and the message goes out when it is back', () async {
    await start();
    final before = server.clients.length;
    final answer = canary.answer;
    canary.answer = (request) async {
      await answer(request);
      if (request.uri.path == '/upload') {
        await server.clients.last.hangUp();
        await session.state.until(
          (state) => state.phase != ConnectionPhase.registered,
        );
      }
    };
    session.outbox.send(
      '#tea',
      Draft(attachments: [await attach('a.png')]),
      isKept: true,
    );
    await soon(() => heard().isNotEmpty);
    expect(server.clients.length, greaterThan(before));
    expect(heard().single, endsWith('/uploads/0'));
  });

  test('it follows somebody who changes their nick', () async {
    await start();
    final answer = canary.answer;
    canary.answer = (request) async {
      if (request.uri.path == '/upload') {
        server.clients.last.say(':bob!u@h NICK carol');
        await soon(() => session.outbox.to('carol').isNotEmpty);
      }
      await answer(request);
    };
    session.outbox.send(
      'bob',
      Draft(attachments: [await attach('a.png')]),
      isKept: true,
    );
    await soon(() => heard().isNotEmpty);
    expect(heard().single, contains('PRIVMSG carol '));
  });

  test('clearing the history stops it and deletes its files', () async {
    await start();
    canary.answer = (request) => Completer<void>().future;
    final (sent, waiting) = (await attach('a.png'), await attach('b.png'));
    session.outbox.send('#tea', Draft(attachments: [sent]), isKept: true);
    drafts.write(
      'one',
      'bob',
      Draft(text: 'hi', attachments: [waiting]),
      isKept: true,
    );
    expect(await connections.clearHistory(), isTrue);
    expect(session.outbox.to('#tea'), isEmpty);
    for (final file in [sent, waiting]) {
      expect(drafts.fileOf(file).existsSync(), isFalse);
    }
    expect(drafts.read('one', 'bob').text, 'hi');
  });

  test('a server that is deleted takes what is on its way along', () async {
    await start();
    canary.answer = (request) => Completer<void>().future;
    final file = await attach('a.png');
    session.outbox.send('#tea', Draft(attachments: [file]), isKept: true);
    await connections.forget('one');
    expect(drafts.fileOf(file).existsSync(), isFalse);
    expect(heard(), isEmpty);
  });

  test(
    'files get ready for the draft, and one that is refused tells',
    () async {
      await start();
      final folder = Directory.systemTemp.createTempSync('picked');
      addTearDown(() => folder.deleteSync(recursive: true));
      ReceivedFile pick(String name, String content) => (
        file: File('${folder.path}/$name')..writeAsStringSync(content),
        name: null,
      );
      drafts.hold('one', '#tea', const Draft(text: 'look'));
      final attaching = session.outbox.attach('#tea', [
        pick('a.txt', 'words'),
        pick('b.jpg', 'no picture'),
        (file: File('${folder.path}/gone.txt'), name: null),
        pick('c.txt', 'words'),
      ]);
      expect(session.outbox.preparingFor('#TEA'), 4);
      final problems = <FileProblem?>{};
      session.outbox.addListener(
        () => problems.add(session.outbox.problemIn('#tea')),
      );
      await attaching;
      expect(session.outbox.preparingFor('#tea'), 0);
      expect(problems, {null, OtherFileProblem.unclean, OtherFileProblem.gone});
      expect(inTea().text, 'look');
      expect(inTea().attachments.map((it) => it.split('/').last), [
        'a.txt',
        'b.jpg',
        'c.txt',
      ]);
    },
  );

  test('a file that we cannot clean goes nowhere', () async {
    await start();
    final files = [
      await attach('a.png'),
      await attach('b.jpg', content: [1]),
    ];
    session.outbox.send('#tea', Draft(attachments: files), isKept: true);
    await settled();
    expect(session.outbox.problemIn('#tea'), OtherFileProblem.unclean);
    expect(inTea().attachments, files);
    expect(uploaded, isEmpty);
    expect(heard(), isEmpty);
  });

  /// Encrypts what we say to bob from now on.
  Future<void> encryptBob() async {
    server.clients.last.say(':bob!u@h PRIVMSG ada :hi');
    await session.targets.until((it) => it.any((it) => it.name == 'bob'));
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await soon(
      () => session.outbox.sendingTo('bob') == FileSending.notEncrypted,
    );
  }

  /// A new film can be on its way from the camera while that happens.
  Future<void> attachTo(String chat) async {
    final folder = Directory.systemTemp.createTempSync('picked');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.txt')..writeAsStringSync('words');
    await session.outbox.attach(chat, [(file: file, name: null)]);
  }

  test('a message that begins with a slash stays one', () async {
    await start();
    session.outbox.send(
      '#tea',
      Draft(text: '//raw QUIT', attachments: [await attach('a.png')]),
      isKept: true,
    );
    session.outbox.cancel(session.outbox.to('#tea').single);
    await soon(() => inTea().text == '//raw QUIT');
    final back = inTea();
    drafts.write('one', '#tea', const Draft(), isKept: true);
    session.outbox.send('#tea', back, isKept: true);
    await soon(() => session.outbox.to('#tea').isEmpty);
    await soon(() => heard().isNotEmpty);
    expect(heard().single, contains(' :/raw QUIT http'));
  });

  test('files for a chat that takes none stay in its draft', () async {
    await start(isLoggedIn: false);
    await attachTo('#tea');
    expect(
      session.outbox.problemIn('#tea'),
      isA<NoFilesHere>().having(
        (it) => it.sending,
        'why',
        FileSending.needsLogin,
      ),
    );
    expect(inTea().attachments, hasLength(1));
  });

  test('files for a chat that is encrypted by now stay in its draft', () async {
    await start();
    await encryptBob();
    await attachTo('bob');
    expect(
      session.outbox.problemIn('bob'),
      isA<NoFilesHere>().having(
        (it) => it.sending,
        'why',
        FileSending.notEncrypted,
      ),
    );
    final draft = drafts.read('one', 'bob');
    expect(draft.attachments, hasLength(1));
    drafts.write('one', 'bob', const Draft(), isKept: false);
    session.outbox.send('bob', draft, isKept: false);
    await soon(() => session.outbox.to('bob').isEmpty);
    expect(uploaded, isEmpty);
    expect(drafts.read('one', 'bob').attachments, draft.attachments);
  });

  test('files for a server that is gone are deleted', () async {
    await start();
    final outbox = session.outbox;
    await connections.forget('one');
    final folder = Directory.systemTemp.createTempSync('picked');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.txt')..writeAsStringSync('words');
    await outbox.attach('#tea', [(file: file, name: null)]);
    expect(file.existsSync(), isFalse);
  });

  test('a whisper to somebody we encrypt for carries no file', () async {
    await start();
    await encryptBob();
    session.outbox.send(
      '#tea',
      Draft(
        answered: (msgid: null, readers: 'bob', isWhisper: true),
        attachments: [await attach('a.png')],
      ),
      isKept: true,
    );
    await settled();
    expect(session.outbox.problemIn('#tea'), isA<NoFilesHere>());
    expect(canary.heardNothing, isTrue);
    expect(inTea().attachments, hasLength(1));
  });

  test('a token that no header can carry stops only its message', () async {
    await start(onToken: ':irc.test TOKEN GENERATE FILEHOST $_files :to\x01k');
    for (final name in ['a.png', 'b.png']) {
      session.outbox.send(
        '#tea',
        Draft(text: name, attachments: [await attach(name)]),
        isKept: true,
      );
    }
    await settled();
    expect(session.outbox.problemIn('#tea'), isA<UploadFailed>());
    expect(inTea().text, 'a.png\nb.png');
    expect(uploaded, isEmpty);
  });

  test('a file that cannot be deleted holds no other message up', () async {
    await start();
    final stuck = await attach('a.png');
    final folder = drafts.fileOf(stuck).parent.path;
    Process.runSync('chmod', ['555', folder]);
    addTearDown(() => Process.runSync('chmod', ['755', folder]));
    for (final file in [stuck, await attach('b.png')]) {
      session.outbox.send('#tea', Draft(attachments: [file]), isKept: true);
    }
    await soon(() => heard().length == 2);
    await settled();
    expect(inTea().isEmpty, isTrue);
  });

  test('a message that waits behind another can be stopped too', () async {
    await start();
    canary.answer = (request) => Completer<void>().future;
    for (final name in ['first', 'second', 'third']) {
      session.outbox.send(
        '#tea',
        Draft(text: name, attachments: [await attach('$name.png')]),
        isKept: true,
      );
    }
    final [first, second, third] = session.outbox.to('#tea');
    session.outbox.cancel(second);
    await soon(() => inTea().text == 'second');
    expect(session.outbox.to('#tea'), [first, third]);
    session.outbox.cancel(first);
    await soon(() => inTea().text == 'first\nsecond');
    session.outbox.cancel(third);
    await settled();
    expect(inTea().text, 'first\nsecond\nthird');
    expect(session.outbox.problemIn('#tea'), isNull);
  });

  test('a file that the host does not take waits to be saved', () async {
    await start();
    canary.answer = (request) =>
        request.response.write('{"max_size": 100, "allowed_extensions": []}');
    final folder = Directory.systemTemp.createTempSync('picked');
    addTearDown(() => folder.deleteSync(recursive: true));
    await session.outbox.attach('#tea', [
      for (final name in ['a.gif', 'b.gif'])
        (
          file: File('${folder.path}/$name')
            ..writeAsBytesSync(gif(1, 1, frames: 9)),
          name: null,
        ),
    ]);
    expect(session.outbox.problemIn('#tea'), isA<FileTooLarge>());
    final files = inTea().attachments;
    expect(files, hasLength(2));
    expect(drafts.fileOf(files.first).existsSync(), isTrue);
    expect(canary.requests, hasLength(1), reason: 'it is asked once');
  });

  test('a host without a real address is no host', () async {
    await start(host: 'obby.world/FILEHOST=https://files.example.test:port');
    expect(session.outbox.sendingTo('#tea'), FileSending.notOffered);
  });

  test('a closed chat takes what is on its way along', () async {
    await start();
    canary.answer = (request) => Completer<void>().future;
    final file = await attach('a.png');
    session.outbox.send('bob', Draft(attachments: [file]), isKept: true);
    await session.forgetClosedChat(session.fold('bob'));
    expect(session.outbox.to('bob'), isEmpty);
    expect(drafts.read('one', session.fold('bob')).isEmpty, isTrue);
    expect(drafts.fileOf(file).existsSync(), isFalse);
    expect(heard(), isEmpty);
  });

  test('nothing leaves for a chat that is encrypted', () async {
    await start();
    server.clients.last.say(':bob!u@h PRIVMSG ada :hi');
    await session.targets.until((it) => it.any((it) => it.name == 'bob'));
    canary.answer = (request) => Completer<void>().future;
    session.outbox.send(
      'bob',
      Draft(text: 'our secret', attachments: [await attach('a.png')]),
      isKept: true,
    );
    await soon(() => canary.requests.any((it) => it.path == '/upload'));
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await soon(() => session.outbox.to('bob').isEmpty);
    expect(session.outbox.problemIn('bob'), OtherFileProblem.encryptionChanged);
    expect(drafts.read('one', session.fold('bob')).text, 'our secret');
    await phone.values.file.save();
    expect(
      File('${phone.folder.path}/values.json').readAsStringSync(),
      isNot(contains('our')),
    );
    await soon(
      () => session.outbox.sendingTo('bob') == FileSending.notEncrypted,
    );
    canary.forget();
    session.outbox.send(
      'bob',
      Draft(attachments: [await attach('a.png')]),
      isKept: true,
    );
    await soon(() => session.outbox.to('bob').isEmpty);
    expect(canary.heardNothing, isTrue);
  });

  test('nothing leaves when the encryption ends while it waits', () async {
    await start();
    final isUploaded = Completer<void>();
    final answer = canary.answer;
    canary.answer = (request) async {
      if (request.uri.path == '/upload') await isUploaded.future;
      await answer(request);
    };
    session.outbox.send(
      '#tea',
      Draft(attachments: [await attach('a.png')]),
      isKept: true,
    );
    await soon(() => canary.requests.any((it) => it.path == '/upload'));
    void act(EncryptionAction action) =>
        session.send(CommandEncryption(nick: 'bob', action: action));
    act(const EncryptionActionStart());
    await session.untilEncryption<EncryptionStateNegotiating>('bob');
    session.outbox.send(
      'bob',
      Draft(text: 'our secret', attachments: [await attach('b.png')]),
      isKept: true,
    );
    act(const EncryptionActionEnd());
    await soon(() => session.outbox.sendingTo('bob') == .offered);
    isUploaded.complete();
    await settled();
    await soon(() => session.outbox.to('bob').isEmpty);
    expect(heard().where((line) => line.contains('bob')), isEmpty);
    expect(drafts.read('one', session.fold('bob')).text, 'our secret');
    expect(uploaded, hasLength(1));
  });

  group('nothing leaves where the engine would refuse a text:', () {
    Future<void> sendsNothing(String chat, FileSending why) async {
      final isRefused = isA<NoFilesHere>().having(
        (it) => it.sending,
        'why',
        why,
      );
      await attachTo(chat);
      expect(session.outbox.problemIn(chat), isRefused);
      final draft = drafts.read('one', session.fold(chat));
      expect(draft.attachments, hasLength(1));
      drafts.write('one', session.fold(chat), const Draft(), isKept: false);
      session.outbox.send(chat, draft, isKept: true);
      await soon(() => session.outbox.to(chat).isEmpty);
      expect(session.outbox.problemIn(chat), isRefused);
      expect(
        drafts.read('one', session.fold(chat)).attachments,
        draft.attachments,
      );
      expect(uploaded, isEmpty);
      expect(await session.say(chat, 'words'), isA<SendFailureWithheld>());
      expect(heard(), isEmpty);
    }

    test('the keys are gone', () async {
      await start(keysAreLost: true);
      await session.keys.until((keys) => keys == .lost);
      expect(session.outbox.sendingTo('bob'), FileSending.keysBlocked);
      expect(session.outbox.sendingTo('#tea'), FileSending.offered);
      await sendsNothing('bob', .keysBlocked);
    });

    test('the person we encrypt with has another nick now', () async {
      await start(encryptsWith: ['bob']);
      server.clients.last.say(':bob!u@h NICK rob');
      await session.targets.until((all) => all.last.name == 'rob');
      expect(session.keys.value, KeysStatus.ready);
      await sendsNothing('bob', .notEncrypted);
    });

    test('they had it before the app started', () async {
      await start(encryptsWith: ['bob', 'rob']);
      expect(session.keys.value, KeysStatus.ready);
      await sendsNothing('bob', .notEncrypted);
    });
  });

  test('a file that was sent without the keys waits for the reader', () async {
    await start(keysAreLost: true);
    await session.keys.until((keys) => keys == .lost);
    final answer = canary.answer;
    final isFree = Completer<void>();
    canary.answer = (request) => isFree.future.then((_) => answer(request));
    session.outbox.send(
      '#tea',
      Draft(attachments: [await attach('open.png')]),
      isKept: true,
    );
    await soon(() => canary.requests.isNotEmpty);
    session.outbox.send(
      'bob',
      Draft(text: 'our secret', attachments: [await attach('my cat.png')]),
      isKept: false,
    );
    session.send(const CommandResetEncryptionIdentity());
    await session.keys.until((keys) => keys == .ready);
    isFree.complete();
    await settled();
    await soon(() => session.outbox.to('bob').isEmpty);
    expect(session.outbox.problemIn('bob'), isA<NoFilesHere>());
    expect(drafts.read('one', session.fold('bob')).text, 'our secret');
    expect(uploaded, hasLength(1));
    await soon(() => heard().isNotEmpty);
    expect(heard().single, contains('#tea'));
  });

  for (final (what, areLost) in [('are here', false), ('are gone', true)]) {
    test('a file that was sent before we knew that the keys $what', () async {
      await start(encryptsWith: ['bob']);
      canary.answer = (request) => Completer<void>().future;
      if (areLost) {
        phone.values.of(Setting.keysMark, server: 'one').value = 'changing';
      }
      final opening = phone.keyStore.opening = Completer();
      session = (await phone.restart())['one']!;
      drafts = phone.drafts;
      session.outbox
        ..send(
          '#tea',
          Draft(attachments: [await attach('open.png')]),
          isKept: true,
        )
        ..send(
          'bob',
          Draft(text: 'our secret', attachments: [await attach('my cat.png')]),
          isKept: false,
        );
      expect(session.outbox.to('bob'), hasLength(1));
      expect(session.keys.value, KeysStatus.loading);
      opening.complete();
      await soon(() => session.outbox.to('bob').isEmpty);
      expect(
        session.outbox.problemIn('bob'),
        areLost ? isA<NoFilesHere>() : OtherFileProblem.encryptionChanged,
      );
      expect(drafts.read('one', session.fold('bob')).text, 'our secret');
      expect(session.outbox.to('#tea'), hasLength(1));
    });
  }

  for (final encryptsWith in [
    <String>[],
    ['NickServ'],
  ]) {
    test('a service gets no files, encrypted with $encryptsWith', () async {
      await start(encryptsWith: encryptsWith);
      expect(session.outbox.sendingTo('NickServ'), FileSending.notHere);
      session.outbox.send(
        'NickServ',
        Draft(attachments: [await attach('a.png')]),
        isKept: true,
      );
      await soon(() => session.outbox.to('NickServ').isEmpty);
      expect(
        session.outbox.problemIn('NickServ'),
        isA<NoFilesHere>().having(
          (it) => it.sending,
          'why',
          FileSending.notHere,
        ),
      );
      expect(
        drafts.read('one', session.fold('NickServ')).attachments,
        hasLength(1),
      );
      expect(uploaded, isEmpty);
    });
  }

  test('a file stops when the disk refuses to encrypt its chat', () async {
    await start();
    canary.answer = (request) => Completer<void>().future;
    session.outbox.send(
      'Bob',
      Draft(text: 'our secret', attachments: [await attach('a.png')]),
      isKept: false,
    );
    await soon(() => canary.requests.any((it) => it.path == '/upload'));
    await phone.values.file.save();
    phone.fillDisk();
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await soon(() => session.outbox.to('bob').isEmpty);
    await session.encryptionRequests.until(
      (all) => all['bob']?.isRefused ?? false,
    );
    expect(session.outbox.problemIn('bob'), OtherFileProblem.encryptionChanged);
    expect(drafts.read('one', session.fold('bob')).text, 'our secret');
    expect(heard(), isEmpty);
    session.outbox.send(
      'bob',
      Draft(text: 'our secret', attachments: [await attach('b.png')]),
      isKept: false,
    );
    await soon(() => session.outbox.to('bob').isEmpty);
    expect(
      session.outbox.problemIn('bob'),
      OtherFileProblem.encryptionChanged,
      reason: 'it could leave in the open once the reader gives up',
    );
    phone.emptyDisk();
  });
}
