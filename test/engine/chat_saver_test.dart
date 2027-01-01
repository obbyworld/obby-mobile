import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:sqlite3/sqlite3.dart';

import '../data/db/history_fixture.dart';
import 'engine_fixture.dart';

const ChatKey bob = (network: network, target: 'bob');
const ChatKey rob = (network: network, target: 'rob');
const ChatKey services = (network: network, target: 'nickserv');

void main() {
  late HistoryStore disk;
  late HistoryStore memory;
  late List<List<ChatChanges>> saved;
  late List<int> diskResults;

  ChatSaver newSaver({
    bool keepsHistory = true,
    Set<String> secrets = const {},
    NetworkKey? missedOwner,
    SavingRules? rules,
  }) => ChatSaver(
    disk: disk,
    memory: memory,
    network: network,
    inMemory: {},
    casemapping: 'ascii',
    rules: rules ?? rulesWith(keepsHistory: keepsHistory),
    mayKeep: (target) => !secrets.contains(target),
    onSaved: (changes, diskResult) {
      saved.add(changes);
      if (diskResult != null) diskResults.add(diskResult);
    },
    missedOwner: missedOwner,
    pauseAfterRefusal: const Duration(seconds: 1),
  );

  setUp(() async {
    disk = await openHistory();
    memory = await HistoryStore.openInMemory();
    addTearDown(memory.closeForAll);
    saved = [];
    diskResults = [];
  });

  test('what cannot be read takes nothing else along', () async {
    final file = newHistoryFile();
    disk = await openHistory(file);
    final saver = newSaver();
    for (var i = 1; i <= 3; i++) {
      saver.addMessage('#general', said('$i', at: i));
    }
    saver
      ..addEdit(edited('late', const MessageEditReact(by: 'bob', emoji: '+')))
      ..addSend(const CommandSend(id: 7, target: '#general', text: 'mine'));
    await saver.idle;
    sqlite3.open(file.path)
      ..execute("UPDATE messages SET message = '{}' WHERE time_ms = 3")
      ..execute("UPDATE waiting_edits SET edit = '{}'")
      ..execute("UPDATE sends SET command = '{}'")
      ..close();

    saver.addMessage('#general', said('4', at: 4, msgid: 'late'));
    await saver.close();
    expect(await disk.texts(), ['1', '2', '', '4']);
    final sends = await disk.read.sends(general);
    expect(sends.map((send) => send.id), [7]);
    for (final message in (await disk.read.window(general)).messages) {
      expect(message.message.reactions, isEmpty);
    }
  });

  test('a step that fails takes none of the next ones along', () async {
    final errors = <Object>[];
    await runZonedGuarded(() async {
      final saver = newSaver()
        ..whenSaved(() => throw StateError('never'))
        ..addMessage('#general', said('hello', at: 1));
      await saver.close();
    }, (error, _) => errors.add(error));
    expect(errors, [isStateError]);
    expect(await disk.texts(), ['hello']);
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

  for (final keepsHistory in [true, false]) {
    test('what ignored people say is saved and never waits, '
        '${keepsHistory ? 'on the disk' : 'in the memory'}', () async {
      final saver = newSaver(keepsHistory: keepsHistory)
        ..markRead('#general', const ReadMarkerAt(timeMs: 1))
        ..addMessage(
          '#general',
          said('ada: hidden', at: 2, mentionsMe: true, ignored: true),
        )
        ..addMessage('#general', said('shown', at: 3));
      await saver.close();
      final store = keepsHistory ? disk : memory;
      expect(await store.texts(), ['ada: hidden', 'shown']);
      final summary = (await store.read.summaries(network)).single;
      expect((summary.unread, summary.mentions), (1, 0));
      expect((await store.read.firstUnread(general))?.timeMs, 3);
    });
  }

  for (final keepsHistory in [true, false]) {
    test('new rules count again what waits, '
        '${keepsHistory ? 'on the disk' : 'in the memory'}', () async {
      final saver = newSaver(keepsHistory: keepsHistory)
        ..markRead('#general', const ReadMarkerAt(timeMs: 2))
        ..addMessage('#general', said('mine', at: 1, msgid: 'm', own: true))
        ..addMessage('#general', said('read tea', at: 2))
        ..addMessage('#general', said('tea', at: 3))
        ..addMessage('#general', said('for maya', at: 3, mentionsMe: true))
        ..addMessage('#general', said('no tea', at: 4, by: 'eve'))
        ..addMessage('#general', said('yes', at: 5, by: 'eve', replyTo: 'm'))
        ..addMessage('#general', said('my tea', at: 6, own: true));
      await saver.idle;
      final store = keepsHistory ? disk : memory;
      Future<(int, int, int)> count(
        List<String> ignored,
        List<String> words,
      ) async {
        saver
          ..rules = rulesWith(
            keepsHistory: keepsHistory,
            ignored: ignored,
            mentionWords: words,
          )
          ..markUnread(nick: 'Maya');
        await saver.idle;
        final ChatSummary(
          :unread,
          :mentions,
          :replies,
        ) = (await store.read.summaries(network))
            .single;
        return (unread, mentions, replies);
      }

      expect(await count([], []), (4, 2, 1));
      expect(await count([], ['tea']), (4, 4, 1));
      saved.clear();
      expect(await count(['eve!*@*'], ['tea']), (2, 2, 0));
      expect(
        [
          for (final change in saved.expand((it) => it))
            for (final row in change.edited)
              (row.message.text, row.message.ignored),
        ],
        [('no tea', true), ('yes', true)],
      );
      expect(await count(['bob!*@*'], []), (2, 1, 1));
      expect(await count([], []), (4, 2, 1));
      await saver.close();
    });
  }

  Future<(int, int)> waiting() async {
    final summary = (await disk.read.summaries(network)).single;
    return (summary.unread, summary.mentions);
  }

  /// Has two messages of bob about tea and one of eve, marked by [rules].
  Future<ChatSaver> withTea(SavingRules rules) async {
    final saver = newSaver(rules: rules)
      ..markUnread(nick: 'maya')
      ..markRead('#general', const ReadMarkerAt(timeMs: 1))
      ..addMessage('#general', said('tea', at: 2, mentionsMe: true))
      ..addMessage('#general', said('more tea', at: 3, mentionsMe: true))
      ..addMessage('#general', said('hello', at: 4, by: 'eve'));
    await saver.idle;
    expect(await waiting(), (3, 2));
    return saver;
  }

  test(
    'the next start ends a count that the end of the app cut short',
    () async {
      final first = await withTea(rulesWith(mentionWords: ['tea']));
      final rules = rulesWith(ignored: ['eve!*@*']);
      first
        ..rules = rules
        ..markUnread(nick: 'maya');
      await first.close();
      expect(await waiting(), (3, 2));

      final second = newSaver(rules: rules)..markUnread(nick: 'maya');
      await second.close();
      expect(await waiting(), (3, 2), reason: 'it was cut short again');

      final third = newSaver(rules: rules)..markUnread(nick: 'maya');
      await third.idle;
      expect(await waiting(), (2, 0));

      saved.clear();
      third.markUnread(nick: 'maya');
      await third.idle;
      expect(saved, hasLength(1), reason: 'all of it is counted');
    },
  );

  test('the next start ends a count that the disk refused', () async {
    final file = newHistoryFile();
    disk = await openHistory(file);
    final first = await withTea(rulesWith());
    final other = sqlite3.open(file.path)
      ..execute('''
        CREATE TRIGGER refuse BEFORE UPDATE ON messages
        BEGIN SELECT RAISE(ROLLBACK, 'no'); END''');
    addTearDown(other.close);
    final rules = rulesWith(ignored: ['bob!*@*']);
    first
      ..rules = rules
      ..markUnread(nick: 'maya');
    await first.close();
    expect(await waiting(), (3, 2));

    other.execute('DROP TRIGGER refuse');
    final second = newSaver(rules: rules)..markUnread(nick: 'maya');
    await second.idle;
    expect(await waiting(), (1, 0));
  });

  test('rules that come back count what others marked meanwhile', () async {
    final rules = rulesWith(mentionWords: ['tea']);
    final saver = await withTea(rules);
    saver
      ..markUnread(nick: 'maya')
      ..rules = rulesWith(mentionWords: ['hello'])
      ..markUnread(nick: 'maya')
      ..addMessage('#general', said('hello', at: 5, mentionsMe: true))
      ..rules = rules
      ..markUnread(nick: 'maya');
    await saver.idle;
    expect(await waiting(), (4, 2));
  });

  test('new messages are saved while many are counted again', () async {
    final saver = newSaver();
    for (var i = 1; i <= 1200; i++) {
      saver.addMessage('#general', said('tea', at: i));
    }
    await saver.idle;
    saved.clear();
    saver
      ..rules = rulesWith(mentionWords: ['tea'])
      ..markUnread(nick: 'maya');
    await soon(() => saved.any((it) => it.any((all) => all.edited.isNotEmpty)));
    saver.addMessage('#general', said('new', at: 2000));
    await saver.idle;
    final order = [
      for (final change in saved.expand((it) => it))
        if (change.added.isEmpty) 'marked' else 'new',
    ];
    expect(order, containsAllInOrder(['marked', 'new', 'marked']));
    expect(await waiting(), (1201, 1200));
  });

  for (final keepsHistory in [true, false]) {
    test('a hole at the end is told, '
        '${keepsHistory ? 'on the disk' : 'in the memory'}', () async {
      final saver = newSaver(keepsHistory: keepsHistory)
        ..addMessage('#general', said('old', at: 1000));
      await saver.idle;
      saved.clear();
      saver.addGap(
        const ObbyEventHistoryGap(
          target: '#general',
          afterMs: 1000,
          beforeMs: 5000,
        ),
      );
      await saver.close();
      expect(saved.expand((it) => it).map((it) => it.chat), [general]);
    });
  }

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

  test('what we may not keep never reaches the disk', () async {
    final saver = newSaver(secrets: {'NickServ', 'nickserv'})
      ..addMessage('NickServ', said('your code is 1234', at: 1, by: 'NickServ'))
      ..addSend(
        const CommandSend(id: 1, target: 'nickserv', text: 'IDENTIFY hunter2'),
      )
      ..markRead('nickserv', const ReadMarkerAt(timeMs: 1));
    await saver.close();
    expect(await disk.read.summaries(network), isEmpty);
    expect(await memory.texts(services), ['your code is 1234']);
    expect(await memory.read.sends(services), hasLength(1));
  });

  test('a file waits in memory, since it comes with its key', () async {
    const file = EncryptedFile(
      url: 'https://irc.example.org/1',
      key: 'key',
      nonce: 'nonce',
      mime: 'image/png',
      name: 'cat.png',
      size: 1,
    );
    final saver = newSaver()
      ..addSend(const CommandSend(id: 1, target: 'bob', text: '', file: file));
    await saver.close();
    expect(await disk.read.sends(bob), isEmpty);
    expect(await memory.read.sends(bob), hasLength(1));
  });

  test('a message notes whether it was private when it was sent', () async {
    final secrets = {'bob'};
    final saver = newSaver(secrets: secrets)
      ..addSend(const CommandSend(id: 1, target: 'bob', text: 'secret'));
    secrets.clear();
    saver.addSend(const CommandSend(id: 2, target: 'bob', text: 'open'));
    await saver.close();
    expect(
      [for (final send in await memory.read.sends(bob)) send.isPrivate],
      [true, false],
    );
    expect(
      [for (final send in await disk.read.sends(bob)) send.isPrivate],
      [false],
    );
  });

  test('a message that may only leave encrypted is private', () async {
    final saver = newSaver()
      ..addSend(
        const CommandSend(
          id: 1,
          target: 'bob',
          text: 'secret',
          encryptedOnly: true,
        ),
      );
    await saver.close();
    expect((await memory.read.sends(bob)).single.isPrivate, isTrue);
    expect(await disk.read.sends(bob), isEmpty);
  });

  test('a message is confirmed wherever it waits', () async {
    final saver = newSaver()
      ..addSend(const CommandSend(id: 1, target: '#general', text: 'one'))
      ..rules = rulesWith(keepsHistory: false)
      ..addSend(const CommandSend(id: 2, target: '#general', text: 'two'))
      ..confirmSend(1)
      ..confirmSend(2);
    await saver.close();
    for (final store in [disk, memory]) {
      expect(await store.read.sends(general), isEmpty);
    }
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

  test('the next run asks again about what only the memory has', () async {
    await disk.save([said('before', at: 1)]);
    final saver = newSaver(keepsHistory: false)
      ..addMessage('bob', said('hello', at: 10))
      ..saveCaughtUp(10)
      ..rules = rulesWith()
      ..addMessage('rob', said('hi', at: 20))
      ..saveCaughtUp(20);
    await saver.close();
    expect(await disk.read.caughtUpMs(network), isNull);
  });

  test('the disk waits for the copy of the server of a pushed text, and '
      'keeps no encrypted one', () async {
    const key = MessageKey(timeMs: 10, seq: 10);
    final saver = newSaver()
      ..addMessage('bob', said('cut', at: 10, msgid: 'a', pushed: true))
      ..replaceMessage('bob', (key: key, message: said('whole', at: 12)));
    await saver.idle;
    expect(await disk.texts(bob), ['whole']);

    saver
      ..addMessage(
        'rob',
        said(
          '',
          at: 10,
          pushed: true,
          encryption: const MessageEncryptionUnreadable(),
        ),
      )
      ..replaceMessage('rob', (
        key: key,
        message: said(
          'secret',
          at: 10,
          encryption: const MessageEncryptionEncrypted(),
        ),
      ));
    await saver.close();
    expect(await memory.texts(rob), ['secret']);
    expect(await disk.texts(rob), isEmpty);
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

  test('a send is confirmed after its chat got a new name', () async {
    final saver = newSaver(secrets: {'bob', 'rob'})
      ..addSend(const CommandSend(id: 1, target: 'bob', text: 'hello'))
      ..renameChat('bob', 'rob');
    await saver.idle;
    expect(await memory.read.sends(rob), hasLength(1));
    saver.confirmSend(1);
    await saver.close();
    expect(await memory.read.sends(rob), isEmpty);
  });

  test('two chats that get one name keep their own histories', () async {
    final saver = newSaver(secrets: {'rob'})
      ..addMessage('rob', said('from rob', at: 1))
      ..addMessage('bob', said('from bob', at: 2))
      ..renameChat('bob', 'rob');
    await saver.close();
    expect(await memory.texts(rob), ['from rob']);
    expect(await disk.texts(rob), isEmpty);
    expect(await disk.texts(bob), ['from bob']);
  });

  test('a reaction we may not keep still shows on a saved message', () async {
    final before = newSaver()
      ..addMessage('#general', said('hello', at: 1, msgid: 'a'));
    await before.close();
    final saver = newSaver(keepsHistory: false)
      ..addEdit(edited('a', const MessageEditReact(by: 'bob', emoji: '+')));
    await saver.close();
    for (final (store, count) in [(memory, 1), (disk, 0)]) {
      final [row] = (await store.read.window(general)).messages;
      expect(row.message.reactions, hasLength(count));
    }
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
    expect(await disk.texts(), ['old', 'missed', 'new']);
  });

  test('a disk that refuses holds nothing back, and notes the hole', () async {
    final file = newHistoryFile();
    disk = await openHistory(file);
    final other = sqlite3.open(file.path)
      ..execute('PRAGMA busy_timeout = 3000');
    addTearDown(other.close);
    final saver = newSaver()
      ..addMessage('#general', said('before', at: 1))
      ..addMessage('#general', said('deleted', at: 2, msgid: 'a'));
    await saver.idle;
    for (final change in ['INSERT', 'UPDATE']) {
      other.execute('''
        CREATE TRIGGER refuse_$change BEFORE $change ON messages
        BEGIN SELECT RAISE(ROLLBACK, 'no'); END''');
    }
    saver.saveCaughtUp(5);
    for (final (i, text) in ['one', 'two'].indexed) {
      saver
        ..addMessage('#general', said(text, at: 10 + i))
        ..addEdit(edited('a', const MessageEditRedact(by: 'op')));
      await saver.idle;
      expect(await memory.texts(), [
        'before',
        '',
        ...['one', 'two'].take(i + 1),
      ]);
    }
    expect(diskResults.toSet(), {
      SqlError.SQLITE_OK,
      SqlError.SQLITE_CONSTRAINT,
    });
    expect(diskResults.last, SqlError.SQLITE_CONSTRAINT);
    expect(await disk.texts(), ['before', 'deleted']);

    other
      ..execute('DROP TRIGGER refuse_INSERT')
      ..execute('DROP TRIGGER refuse_UPDATE');
    await soon(() => diskResults.last == SqlError.SQLITE_OK);
    saver
      ..addMessage('#general', said('after', at: 20))
      ..saveCaughtUp(20);
    await saver.close();
    expect(await disk.read.caughtUpMs(network), 5);
    final window = await disk.read.window(general);
    expect(window.texts, ['after']);
    expect((window.older as MissingHere).gap, const HistoryGap(9, 12));
    final past = await disk.read.before(general, (timeMs: 9, id: 0));
    expect(past.texts, ['before', '']);
    expect(await memory.texts(), ['before', '', 'one', 'two', 'after']);
  });

  test('a disk that refused hears the new names first', () async {
    final guest = (address: network.address, login: '', bouncerNetwork: '');
    const lounge = (network: network, target: '#lounge');
    final file = newHistoryFile();
    disk = await openHistory(file);
    await disk.save(
      [said('as a guest', at: 1)],
      chat: (network: guest, target: '#general'),
    );
    final other = sqlite3.open(file.path)
      ..execute('PRAGMA busy_timeout = 3000')
      ..execute('''
        CREATE TRIGGER refuse BEFORE UPDATE ON networks
        BEGIN SELECT RAISE(ROLLBACK, 'no'); END''');
    addTearDown(other.close);
    final saver = newSaver(missedOwner: guest)
      ..renameChat('#general', '#lounge')
      ..renameChat('#lounge', '#general')
      ..renameChat('#general', '#lounge')
      ..markRead('#lounge', const ReadMarkerAt(timeMs: 5))
      ..addMessage('#lounge', said('missed', at: 10));
    await saver.idle;
    expect(await memory.texts(lounge), ['missed']);
    expect(await disk.read.summaries(network), isEmpty);

    other.execute('DROP TRIGGER refuse');
    await soon(() => diskResults.last == SqlError.SQLITE_OK);
    saver.addMessage('#lounge', said('after', at: 20));
    await saver.close();
    final [chat] = await disk.read.summaries(network);
    expect(chat.target, '#lounge');
    expect(chat.readMs, 5);
    expect(await disk.texts(lounge), ['after']);
    final past = await disk.read.before(lounge, (timeMs: 9, id: 0));
    expect(past.texts, ['as a guest']);
  });
}
