import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_database.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:sqlite3/sqlite3.dart';

import 'history_fixture.dart';
import 'schema/schema.dart';

void main() {
  test('one isolate reads while another one writes', () async {
    final store = await openHistory();
    final ports = store.ports;
    final writing = Isolate.run(() async {
      final engine = await HistoryStore.connect(ports);
      for (var batch = 0; batch < 40; batch++) {
        await engine.save([
          for (var i = 0; i < 100; i++) said('m', at: batch * 100 + i),
        ]);
      }
      await engine.close();
    });
    var isWriting = true;
    final written = writing.whenComplete(() => isWriting = false);
    final sizes = <int>[];
    while (isWriting) {
      final count = await store.count();
      final window = await store.read.window(general);
      expect(window.messages.length, anyOf(0, 100));
      sizes.add(count);
    }
    await written;
    expect(sizes.map((size) => size % 100).toSet(), {0});
    expect(sizes.toSet().length, greaterThan(5));
    expect(await store.count(), 4000);
  });

  test('closing ends what was begun and lets nothing else begin', () async {
    final file = newHistoryFile();
    final store = await HistoryStore.open(file);
    final begun = [
      for (var batch = 0; batch < 20; batch++)
        store.save([
          for (var i = 0; i < 100; i++) said('m', at: batch * 100 + i),
        ]),
    ].wait;
    final closed = store.closeForAll();
    await expectLater(
      store.read.window(general),
      throwsA(isA<HistoryClosedException>()),
    );
    await begun;
    await closed;
    final next = await openHistory(file);
    expect(await next.count(), 2000);
  });

  test('a stop anywhere in the first start leaves a file that opens', () async {
    final statements = await _statementsOfFirstStart();
    expect(statements.length, greaterThan(15));

    for (var done = 0; done <= statements.length; done++) {
      final file = newHistoryFile();
      final raw = sqlite3.open(file.path);
      setUpHistory(raw);
      statements.take(done).forEach(raw.execute);
      raw.close();
      final store = await HistoryStore.open(file);
      expect(store.damaged, isNull);
      await store.save([said('hello', at: 10)]);
      await store.closeForAll();
      _expectSoundFile(file);
    }
  });

  test('opening waits for another connection that is busy', () async {
    final file = newHistoryFile();
    final other = sqlite3.open(file.path)..execute('BEGIN EXCLUSIVE');
    addTearDown(other.close);
    final opening = openHistory(file);
    // The profiler of a test on Linux interrupts every sleep of SQLite, so
    // there it gives up after about 400 ms.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    other.execute('COMMIT');
    expect((await opening).damaged, isNull);
  });

  test('two connections to one file wait for each other', () async {
    final file = newHistoryFile();
    final app = await openHistory(file);
    final background = await openHistory(file);
    await Future.wait([
      for (var batch = 0; batch < 20; batch++)
        for (final (index, store) in [app, background].indexed)
          store.save([said('m', at: batch, msgid: '$index-$batch')]),
    ]);
    expect(await app.count(), 40);
  });

  group('a process killed while writing', () {
    final flutter = Platform.environment['FLUTTER_ROOT'];
    final dart = '$flutter/bin/cache/dart-sdk/bin/dart';
    const run = ['run', 'test/data/db/endless_writer.dart'];

    // The first run may have to compile the engine, which takes minutes.
    setUpAll(() async {
      final built = await Process.run(dart, run);
      expect(built.exitCode, 0, reason: '${built.stderr}');
    });

    test('leaves whole batches', () async {
      final file = newHistoryFile();
      final process = await Process.start(dart, [...run, file.path]);
      final lines = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map(int.tryParse)
          .where((line) => line != null);
      var writer = 0;
      var reported = 0;
      await for (final line in lines) {
        if (writer == 0) {
          writer = line!;
          addTearDown(() => Process.killPid(writer, ProcessSignal.sigkill));
          continue;
        }
        reported = line!;
        if (reported == 30) Process.killPid(writer, ProcessSignal.sigkill);
      }

      final store = await openHistory(file);
      final count = await store.count();
      expect(store.damaged, isNull);
      expect(count % 50, 0);
      expect(count, greaterThanOrEqualTo((reported + 1) * 50));
      _expectSoundFile(file);
    }, timeout: const Timeout(Duration(minutes: 1)));
  });

  group('deleted text', () {
    const secret = 'xylophone';

    bool isOnDisk(File file) => file.parent
        .listSync()
        .whereType<File>()
        .map((file) => latin1.decode(file.readAsBytesSync()).toLowerCase())
        .any((bytes) => bytes.contains(secret));

    Future<(HistoryStore, File)> withSecret() async {
      final file = newHistoryFile();
      final store = await openHistory(file);
      await store.save([
        for (var i = 0; i < 200; i++) said('filler word$i', at: i),
        said(secret, at: 500, msgid: 'a', tags: {'+note': secret}),
      ]);
      expect(isOnDisk(file), isTrue);
      return (store, file);
    }

    test('leaves the disk when a message is redacted', () async {
      final (store, file) = await withSecret();
      await store.save(
        [],
        edits: [edited('a', const MessageEditRedact(by: 'op'))],
      );
      expect(isOnDisk(file), isFalse);
    });

    test('leaves the journal after a stop before the cleanup', () async {
      final file = newHistoryFile();
      final first = await HistoryStore.open(file);
      addTearDown(first.closeForAll);
      await first.save([said(secret, at: 500, msgid: 'a')]);
      sqlite3.open(file.path)
        ..execute('PRAGMA secure_delete = ON')
        ..execute('DELETE FROM messages')
        ..close();
      expect(isOnDisk(file), isTrue);
      final second = await openHistory(file);
      await second.save([said('hello', at: 600)]);
      expect(isOnDisk(file), isFalse);
    });

    test('leaves the disk when a chat is cleared', () async {
      final (store, file) = await withSecret();
      await store.write.clearChat(general);
      expect(isOnDisk(file), isFalse);
    });

    test('leaves the disk when everything is cleared', () async {
      final (store, file) = await withSecret();
      await store.write.clearEverything();
      expect(isOnDisk(file), isFalse);
    });

    test('leaves the disk when the history is too large', () async {
      final (store, file) = await withSecret();
      await store.write.trim(1);
      expect(isOnDisk(file), isFalse);
    });
  });

  test('a large deletion leaves a search index that works', () async {
    final file = newHistoryFile();
    final store = await openHistory(file);
    const other = (network: network, target: '#other');
    await store.save([for (var i = 0; i < 3000; i++) said('apple', at: i)]);
    await store.save(
      [said('pear', at: 10, msgid: 'a'), said('apple', at: 20, msgid: 'b')],
      chat: other,
      edits: [edited('a', const MessageEditRedact(by: 'op'))],
    );
    await store.write.clearChat(general);
    final found = await store.read.search(const HistorySearch(text: 'apple'));
    expect(found.hits.single.chat, other);
    await store.write.clearChat(other);
    _expectSoundFile(file);
  });

  group('a file we cannot use', () {
    test('is set aside when it is damaged, never deleted', () async {
      final file = newHistoryFile()..writeAsStringSync('not a database' * 100);
      final store = await openHistory(file);
      expect(store.damaged!.readAsStringSync(), startsWith('not a database'));
      await store.save([said('hello', at: 10)]);
      expect(await store.texts(), ['hello']);
    });

    test('is set aside at the next start when a page is damaged', () async {
      final file = newHistoryFile();
      final store = await HistoryStore.open(file);
      await store.save([
        for (var i = 0; i < 2000; i++) said('message $i ${'x' * 200}', at: i),
      ]);
      await store.closeForAll();
      final bytes = file.readAsBytesSync();
      bytes.fillRange(bytes.length ~/ 2, bytes.length, 0x7f);
      file.writeAsBytesSync(bytes);

      final broken = await HistoryStore.open(file);
      await expectLater(
        broken.read.window(general, limit: 5000),
        throwsA(isA<DriftRemoteException>()),
      );
      await broken.closeForAll();

      final next = await HistoryStore.open(file);
      expect(next.damaged!.existsSync(), isTrue);
      expect(await next.texts(), isEmpty);
      await next.save([said('hello', at: 10)]);
      await next.closeForAll();
      expect(await (await openHistory(file)).texts(), ['hello']);
    });

    for (final (clearing, clear) in [
      ('a server', (HistoryStore store) => store.write.clearServer(network)),
      ('everything', (HistoryStore store) => store.write.clearEverything()),
    ]) {
      test('is the only one kept, until $clearing is cleared', () async {
        final file = newHistoryFile();
        for (final content in ['first', 'second']) {
          file.writeAsStringSync(content * 1000);
          await (await HistoryStore.open(file)).closeForAll();
        }
        List<String> aside() => [
          for (final entry in file.parent.listSync())
            if (entry.path.contains('damaged')) entry.path,
        ];
        expect(File(aside().single).readAsStringSync(), startsWith('second'));
        await clear(await openHistory(file));
        expect(aside(), isEmpty);
      });
    }

    test('from a newer app is left as it is', () async {
      final file = newHistoryFile();
      await (await HistoryStore.open(file)).closeForAll();
      int version() {
        final raw = sqlite3.open(file.path);
        final version = raw.userVersion;
        raw.close();
        return version;
      }

      sqlite3.open(file.path)
        ..userVersion = 99
        ..close();
      for (var start = 0; start < 2; start++) {
        await expectLater(
          HistoryStore.open(file),
          throwsA(isA<HistoryTooNewException>()),
        );
        expect(version(), 99);
      }
    });
  });

  group('schema', () {
    final verifier = SchemaVerifier(GeneratedHelper());

    for (final version in GeneratedHelper.versions) {
      test('version $version opens in this app', () async {
        final database = HistoryDatabase(await verifier.startAt(version));
        addTearDown(database.close);
        await verifier.migrateAndValidate(database, database.schemaVersion);
      });
    }
  });

  test('a stop in the middle of an update does not lock us out', () async {
    final file = newHistoryFile();
    final before = await HistoryStore.open(file);
    await before.save([said('hello', at: 10)]);
    await before.closeForAll();
    // SQLite had made the column, and drift had not saved the version yet.
    sqlite3.open(file.path)
      ..userVersion = 1
      ..close();
    for (var start = 0; start < 2; start++) {
      final store = await HistoryStore.open(file);
      expect(await store.texts(), ['hello']);
      await store.closeForAll();
    }
  });

  test('a message saved by an earlier app still opens', () async {
    final file = newHistoryFile();
    await (await HistoryStore.open(file)).closeForAll();
    sqlite3.open(file.path)
      ..execute(
        'INSERT INTO networks (address, login, bouncer_network) '
        "VALUES (?, ?, '')",
        [network.address, network.login],
      )
      ..execute("INSERT INTO chats (network, target) VALUES (1, '#general')")
      ..execute(
        'INSERT INTO messages '
        '(chat, time_ms, msgid, message, unread_weight, words, marks) '
        "VALUES (1, 10, 'a', ?, 1, 'hello', 'c1 n1')",
        [_messageOfVersion1],
      )
      ..close();
    final store = await openHistory(file);
    final page = await store.read.search(const HistorySearch(text: 'hello'));
    final message = page.hits.single.message.message;
    expect(message.kind, isA<MessageKindCtcp>());
    expect(message.linkPreview!.title, 'Example');
    expect(message.reactions, {
      '👍': ['eve'],
    });
  });
}

void _expectSoundFile(File file) {
  final raw = sqlite3.open(file.path);
  addTearDown(raw.close);
  expect(raw.select('PRAGMA integrity_check').single.values, ['ok']);
  raw.execute(
    'INSERT INTO message_index (message_index, rank) '
    "VALUES ('integrity-check', 1)",
  );
}

Future<List<String>> _statementsOfFirstStart() async {
  final printed = <String>[];
  final database = HistoryDatabase(NativeDatabase.memory(logStatements: true));
  await runZoned(
    () => database.customSelect('SELECT 1').get(),
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) => printed.add(line),
    ),
  );
  await database.close();
  return [
    for (final match in RegExp(
      r'Sent ((?:CREATE|INSERT).*?) with args \[',
    ).allMatches(printed.join()))
      match[1]!,
  ];
}

const _messageOfVersion1 =
    '{"key":{"time_ms":10,"seq":1},"msgid":"a","sender":"bob",'
    '"kind":{"type":"ctcp","command":"ACTION"},"text":"hello",'
    '"account":"bob","host":"example.org","context":null,"recipient":null,'
    '"mentions_me":false,"tags":{"+note":"x"},"historical":true,"own":false,'
    '"reply_to":"b","reactions":{"👍":["eve"]},'
    '"link_preview":{"title":"Example","snippet":null,"image":null},'
    '"redacted":null}';
