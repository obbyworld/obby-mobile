import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:sqlite3/sqlite3.dart';

import '../data/db/history_fixture.dart';

const ChatKey bob = (network: network, target: 'bob');
const ChatKey services = (network: network, target: 'nickserv');

void main() {
  late HistoryStore disk;
  late HistoryStore memory;
  late List<List<ChatChanges>> saved;
  late List<int?> failures;

  ChatSaver newSaver({bool keepsHistory = true}) => ChatSaver(
    disk: disk,
    memory: memory,
    network: network,
    casemapping: 'ascii',
    channelPrefixes: '#',
    keepsHistory: keepsHistory,
    onSaved: saved.add,
    onFailure: failures.add,
  )..areKeysKnown = true;

  setUp(() async {
    disk = await openHistory();
    memory = await HistoryStore.openInMemory();
    addTearDown(memory.closeForAll);
    saved = [];
    failures = [];
  });

  test('a hole is saved together with the message behind it', () async {
    final saver = newSaver()..addMessage('#general', said('old', at: 1000));
    await saver.close();
    saver
      ..addGap(
        const ObbyEventHistoryGap(
          target: '#General',
          afterMs: 1000,
          beforeMs: 5000,
        ),
      )
      ..addMessage('#general', said('new', at: 5000));
    await saver.close();

    expect(saved, hasLength(2));
    final window = await disk.read.window(general);
    expect(window.texts, ['new']);
    expect(window.older, isA<MissingHere>());
  });

  test('a burst costs few writes and stays in order', () async {
    final saver = newSaver();
    for (var i = 1; i <= 500; i++) {
      saver.addMessage(i.isEven ? '#general' : '#other', said('$i', at: i));
      if (i % 50 == 0) await Future<void>.delayed(Duration.zero);
    }
    await saver.close();
    expect(await disk.count(), 250);
    expect(saved.length, lessThan(11));
  });

  test('what services say never reaches the disk', () async {
    final saver = newSaver()
      ..addMessage('NickServ', said('your code is 1234', at: 1, by: 'NickServ'))
      ..addSend(
        const CommandSend(id: 1, target: 'nickserv', text: 'IDENTIFY hunter2'),
      );
    await saver.close();
    expect(await disk.read.summaries(network), isEmpty);
    expect(await disk.read.sends(services), isEmpty);
    expect(await memory.texts(services), ['your code is 1234']);
  });

  test('an encrypted message never joins the plain ones before it', () async {
    final secret = said(
      'secret',
      at: 2,
      encryption: const MessageEncryptionEncrypted(),
    );
    final saver = newSaver()
      ..addMessage('bob', said('plain', at: 1))
      ..encrypted.follow(
        ObbyEventModelChanged(
          change: ModelChangeMessageAdded(
            target: 'Bob',
            key: secret.key,
            message: secret,
            mentions: 0,
            unread: 0,
          ),
        ),
      )
      ..addMessage('Bob', secret);
    await saver.close();
    expect(await disk.texts(bob), ['plain']);
    expect(await memory.texts(bob), ['secret']);
  });

  test('a page of a chat that was encrypted once', () async {
    final saver = newSaver()
      ..addPage(
        ObbyEventHistoryPage(
          target: 'bob',
          messages: [
            said(
              'secret',
              at: 1,
              encryption: const MessageEncryptionEncrypted(),
            ),
            said('plain', at: 2),
          ],
          edits: const [],
          afterMs: 0,
          beforeMs: 3,
          isEmpty: false,
        ),
      );
    await saver.close();
    expect(await disk.texts(bob), ['plain']);
  });

  test('without history a message stays in memory', () async {
    final saver = newSaver(keepsHistory: false)
      ..addMessage('#general', said('hello', at: 1));
    await saver.close();
    expect(await disk.texts(), isEmpty);
    expect(await memory.texts(), ['hello']);
  });

  test('a sent message waits on the disk until the server took it', () async {
    const command = CommandSend(id: 9, target: '#general', text: 'hi');
    final saver = newSaver()..addSend(command);
    await saver.close();
    expect(await disk.read.sends(general), hasLength(1));
    saver
      ..addMessage('#general', said('hi', at: 1, own: true))
      ..confirmSend(9);
    await saver.close();
    expect(await disk.read.sends(general), isEmpty);

    saver
      ..addSend(const CommandSend(id: 10, target: '#general', text: 'no'))
      ..failSend(10, const SendFailureUnanswered());
    await saver.close();
    expect((await disk.read.sends(general)).single.failure, isNotNull);
  });

  test('a renamed chat takes its history along', () async {
    final saver = newSaver()
      ..addMessage('#general', said('before', at: 1))
      ..renameChat('#general', '#Lounge')
      ..addMessage('#lounge', said('after', at: 2));
    await saver.close();
    expect(await disk.texts((network: network, target: '#lounge')), [
      'before',
      'after',
    ]);
  });

  test('a page closes a hole, and only the part it covers', () async {
    final saver = newSaver()
      ..addMessage('#general', said('old', at: 1000))
      ..addGap(
        const ObbyEventHistoryGap(
          target: '#general',
          afterMs: 1000,
          beforeMs: 5000,
        ),
      )
      ..addMessage('#general', said('new', at: 5000));
    void answer(List<ChatMessage> messages, {required int afterMs}) =>
        saver.addPage(
          ObbyEventHistoryPage(
            target: '#general',
            messages: messages,
            edits: const [],
            isEmpty: messages.isEmpty,
            afterMs: afterMs,
            beforeMs: 5001,
          ),
        );

    answer([said('missed', at: 3000)], afterMs: 2999);
    await saver.close();
    final window = await disk.read.window(general);
    expect(window.texts, ['missed', 'new']);
    expect((window.older as MissingHere).gap, const HistoryGap(1000, 3000));

    answer([said('missed', at: 3000)], afterMs: 999);
    await saver.close();
    expect(await disk.texts(), ['old', 'missed', 'missed', 'new']);
  });

  test(
    'a write that can never work is left out, and the rest goes on',
    () async {
      final file = newHistoryFile();
      disk = await openHistory(file);
      final other = sqlite3.open(file.path)
        ..execute('''
        CREATE TRIGGER refuse BEFORE INSERT ON messages
        BEGIN SELECT RAISE(ABORT, 'no'); END''');
      addTearDown(other.close);
      final saver = newSaver()..addMessage('#general', said('secret', at: 1));
      await saver.close();
      other.execute('DROP TRIGGER refuse');
      saver.addMessage('#general', said('kept', at: 2));
      await saver.close();
      expect(failures, [SqlError.SQLITE_CONSTRAINT, null]);
      expect(await disk.texts(), ['kept']);
    },
  );
}
