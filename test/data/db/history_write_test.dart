import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_database.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/db/history_writer.dart';

import 'history_fixture.dart';

void main() {
  test('messages are in order of time, then of arrival', () async {
    final store = await openHistory();
    await store.save([
      said('third', at: 30),
      said('first', at: 10),
      said('second', at: 20),
      said('second, later', at: 20),
    ]);
    expect(await store.texts(), ['first', 'second', 'second, later', 'third']);
  });

  test('a message with a known msgid is saved once', () async {
    final store = await openHistory();
    await store.save([said('hello', at: 10, msgid: 'a')]);
    final changes = await store.save([
      said('hello', at: 10, msgid: 'a', historical: true),
      said('new', at: 20, msgid: 'b'),
      said('new', at: 20, msgid: 'b'),
    ]);
    expect(await store.texts(), ['hello', 'new']);
    expect(changes!.added.single.message.text, 'new');
  });

  test(
    'without a msgid only the replay of a saved message is a copy',
    () async {
      final store = await openHistory();
      await store.save([said('lol', at: 10), said('lol', at: 10)]);
      expect(await store.texts(), ['lol', 'lol']);
      await store.save([said('lol', at: 10, historical: true)]);
      expect(await store.texts(), ['lol', 'lol']);
    },
  );

  group('without a msgid', () {
    ChatMessage lol({String? msgid, bool historical = false}) =>
        said('lol', at: 10, msgid: msgid, historical: historical);

    test('two equal messages in one page are two messages', () async {
      final store = await openHistory();
      final page = [lol(historical: true), lol(historical: true)];
      await store.save(page);
      expect(await store.texts(), ['lol', 'lol']);
      await store.save(page);
      expect(await store.texts(), ['lol', 'lol']);
    });

    test('each saved message has one copy in a page', () async {
      final store = await openHistory();
      await store.save([lol()]);
      await store.save([lol(historical: true), lol(historical: true)]);
      expect(await store.texts(), ['lol', 'lol']);
    });

    test('live, the copy from history with one is the same message', () async {
      final store = await openHistory();
      await store.save([lol()]);
      await store.save([lol(msgid: 'a', historical: true)]);
      expect(await store.texts(), ['lol']);
      await store.save(
        [],
        edits: [edited('a', const MessageEditRedact(by: 'op'))],
      );
      expect(await store.texts(), ['']);
    });

    test('in history, the live copy with one is the same message', () async {
      final store = await openHistory();
      await store.save([lol(msgid: 'a')]);
      await store.save([lol(historical: true)]);
      expect(await store.texts(), ['lol']);
    });

    test('people kicked in one moment are not copies', () async {
      final store = await openHistory();
      final page = [
        for (final nick in ['eve', 'bob'])
          said(
            'spam',
            at: 10,
            kind: MessageKindKick(target: nick),
            historical: true,
          ),
      ];
      await store.save([page.first]);
      await store.save(page);
      expect(await store.texts(), ['spam', 'spam']);
    });
  });

  test('the same msgid in two chats is two messages', () async {
    final store = await openHistory();
    const other = (network: network, target: '#other');
    await store.save([said('here', at: 10, msgid: 'a')]);
    await store.save([said('there', at: 10, msgid: 'a')], chat: other);
    expect(await store.texts(), ['here']);
    expect(await store.texts(other), ['there']);
  });

  test('two networks of one bouncer never share a chat', () async {
    final store = await openHistory();
    ChatKey behind(String id) => (
      network: (
        address: 'bnc.example.org:6697',
        login: 'ada',
        bouncerNetwork: id,
      ),
      target: '#general',
    );
    await store.save([said('one', at: 10)], chat: behind('1'));
    await store.save([said('two', at: 10)], chat: behind('2'));
    expect(await store.texts(behind('1')), ['one']);
    expect(await store.texts(behind('2')), ['two']);
  });

  test('two logins to one network never share a chat', () async {
    final store = await openHistory();
    const guest = (
      network: (address: 'irc.example.org:6697', login: '', bouncerNetwork: ''),
      target: '#general',
    );
    await store.save([said('as ada', at: 10)]);
    await store.save([said('as a guest', at: 10)], chat: guest);
    expect(await store.texts(), ['as ada']);
    expect(await store.texts(guest), ['as a guest']);
  });

  group('edits', () {
    const react = MessageEditReact(by: 'eve', emoji: '👍');
    const redact = MessageEditRedact(by: 'op', reason: 'spam');

    Future<ChatMessage> only(HistoryStore store) async =>
        (await store.read.window(general))!.messages.single.message;

    test('change the saved message and are reported', () async {
      final store = await openHistory();
      await store.save([said('hello', at: 10, msgid: 'a')]);
      final changes = await store.save([], edits: [edited('a', react)]);
      expect(changes!.edited.single.message.reactions, {
        '👍': ['eve'],
      });
      expect((await only(store)).reactions, {
        '👍': ['eve'],
      });
    });

    test('wait for a message that arrives in a later write', () async {
      final store = await openHistory();
      await store.save([], edits: [edited('a', react)]);
      await store.save([said('hello', at: 10, msgid: 'a')]);
      expect((await only(store)).reactions, {
        '👍': ['eve'],
      });
    });

    test('a deletion that comes first keeps the text out', () async {
      final store = await openHistory();
      await store.save([], edits: [edited('a', redact)]);
      await store.save([said('hello', at: 10, msgid: 'a')]);
      final message = await only(store);
      expect(message.text, isEmpty);
      expect(message.redacted!.by, 'op');
    });

    test('fetching a deleted message again does not bring it back', () async {
      final store = await openHistory();
      await store.save([said('hello', at: 10, msgid: 'a')]);
      await store.save([], edits: [edited('a', redact)]);
      await store.save([said('hello', at: 10, msgid: 'a', historical: true)]);
      await store.save([], edits: [edited('a', react)]);
      final message = await only(store);
      expect(message.text, isEmpty);
      expect(message.reactions, isEmpty);
      expect(message.redacted!.reason, 'spam');
    });

    test('a message replayed as deleted deletes the saved one', () async {
      final store = await openHistory();
      await store.save([said('hello', at: 10, msgid: 'a')]);
      await store.save([
        said(
          'hello',
          at: 10,
          msgid: 'a',
          historical: true,
          redacted: const Redaction(by: 'op'),
        ),
      ]);
      expect((await only(store)).text, isEmpty);
    });

    test('replayed for a message we have are ignored, bar deletions', () async {
      final store = await openHistory();
      await store.save(
        [said('hello', at: 10, msgid: 'a')],
        edits: [edited('a', react)],
      );
      const page = ServerPage((fromMs: 0, toMs: 20), isEmpty: false);
      await store.save([], edits: [edited('a', react)], page: page);
      expect((await only(store)).reactions, {
        '👍': ['eve'],
      });
      await store.save([], edits: [edited('a', redact)], page: page);
      expect((await only(store)).text, isEmpty);
    });

    test('a message replayed as deleted keeps its place', () async {
      final store = await openHistory();
      await store.save([said('hello', at: 10, msgid: 'a')]);
      await store.save([
        said(
          '',
          at: 99,
          msgid: 'a',
          redacted: const Redaction(by: 'op'),
        ),
      ]);
      expect((await only(store)).key.timeMs, 10);
    });

    test('a waiting deletion is not pushed out by other edits', () async {
      final store = await openHistory();
      await store.save([], edits: [edited('a', redact)]);
      await store.save(
        [],
        edits: [for (var i = 0; i < 1500; i++) edited('b$i', react)],
      );
      await store.save([said('hello', at: 10, msgid: 'a')]);
      expect((await only(store)).text, isEmpty);
    });

    test('a deletion empties everything that may quote the message', () async {
      final store = await openHistory();
      await store.save(
        [
          said('hello', at: 10, msgid: 'a', tags: {'+note': 'hello'}),
        ],
        edits: [
          edited(
            'a',
            const MessageEditPreview(preview: LinkPreview(title: 'hello')),
          ),
          edited('a', react),
          edited('a', redact),
        ],
      );
      expect((await only(store)).toJson().toString(), isNot(contains('hello')));
    });
  });

  group('keeping', () {
    const redact = MessageEditRedact(by: 'op');

    for (final keeping in [
      Keeping.historyOff,
      Keeping.encrypted,
      Keeping.service,
    ]) {
      test('nothing of a chat that is ${keeping.name} is saved', () async {
        final store = await openHistory();
        await store.save([said('secret', at: 10)], keeping: keeping);
        await store.write.markRead(general, keeping, 10);
        final id = await store.write.addSend(
          general,
          keeping,
          timeMs: 10,
          command: const CommandSendMessage(target: '#general', text: 'secret'),
        );
        expect(id, isNull);
        expect(await store.read.messageCount(), 0);
        expect(await store.read.summaries(network), isEmpty);
      });

      test('a chat that becomes ${keeping.name} keeps its past, and '
          'deletions still reach it', () async {
        final store = await openHistory();
        await store.save([
          said('stays', at: 10, msgid: 'a'),
          said('goes', at: 20, msgid: 'b'),
        ]);
        await store.save(
          [said('unsaved', at: 30)],
          edits: [edited('b', redact)],
          keeping: keeping,
        );
        expect(await store.texts(), ['stays', '']);
      });
    }

    test('what was said while saving was off is a gap', () async {
      final store = await openHistory();
      await store.save([said('before', at: 10)]);
      await store.save([said('unsaved', at: 20)], keeping: Keeping.historyOff);
      await store.save([said('after', at: 30)]);
      final window = await store.read.window(general);
      expect(window!.texts, ['after']);
      expect((window.older as MissingHere).gap.afterMs, 10);
    });

    test('unsaved messages that arrive out of order are a gap too', () async {
      final store = await openHistory();
      await store.save([said('m10', at: 10), said('m50', at: 50)]);
      await store.save([said('unsaved', at: 40)], keeping: Keeping.historyOff);
      final window = await store.read.window(general);
      expect(window!.texts, ['m50']);
      expect((window.older as MissingHere).gap, const HistoryGap(39, 41));
    });

    test('a gap is recorded while saving is off', () async {
      final store = await openHistory();
      await store.save([said('before', at: 10)]);
      await store.save(
        [],
        gap: (fromMs: 10, toMs: 50),
        keeping: Keeping.historyOff,
      );
      await store.save([said('after', at: 50)]);
      expect(await store.texts(), ['after']);
    });

    test(
      'a gap that comes after the messages behind it is a mistake',
      () async {
        final store = await openHistory();
        await store.save([said('before', at: 10), said('after', at: 50)]);
        await expectLater(
          store.save([], gap: (fromMs: 10, toMs: 50)),
          throwsA(isA<AssertionError>()),
        );
      },
    );

    test('a history in memory keeps every chat', () async {
      final store = await HistoryStore.openInMemory();
      addTearDown(store.closeForAll);
      await store.save([said('secret', at: 10)], keeping: Keeping.encrypted);
      final row = (await store.read.window(general))!.messages.single;
      expect(row.message.text, 'secret');
      expect(row.id, greaterThan(1 << 40));
    });
  });

  group('unread', () {
    Future<ChatSummary> summary(HistoryStore store) async =>
        (await store.read.summaries(network)).single;

    test('counts wait until the server has told us its marker', () async {
      final store = await openHistory();
      await store.save([said('hello', at: 10)]);
      expect((await summary(store)).readMs, isNull);
      expect((await summary(store)).unread, 0);
      await store.write.markRead(general, Keeping.saved, 0);
      expect((await summary(store)).unread, 1);
    });

    test('only what others said after the marker counts', () async {
      final store = await openHistory();
      await store.write.markRead(general, Keeping.saved, 10);
      await store.save([
        said('read', at: 10),
        said('mine', at: 20, own: true),
        said('', at: 30, kind: const MessageKindJoin()),
        said('hello', at: 40, msgid: 'a'),
        said('hello ada', at: 50, mentionsMe: true),
      ]);
      expect((await summary(store)).unread, 2);
      expect((await summary(store)).mentions, 1);
      expect((await summary(store)).newestMs, 50);
      await store.save(
        [],
        edits: [edited('a', const MessageEditRedact(by: 'op'))],
      );
      expect((await summary(store)).unread, 1);
    });

    test('a reply to us counts as a mention', () async {
      final store = await openHistory();
      await store.write.markRead(general, Keeping.saved, 0);
      await store.save([said('mine', at: 10, msgid: 'a', own: true)]);
      await store.save([said('sure', at: 20, replyTo: 'a')]);
      expect((await summary(store)).mentions, 1);
    });

    test('the marker never moves back', () async {
      final store = await openHistory();
      await store.write.markRead(general, Keeping.saved, 50);
      await store.write.markRead(general, Keeping.saved, 20);
      expect((await summary(store)).readMs, 50);
    });
  });

  test('an unconfirmed message survives a restart as failed', () async {
    final file = newHistoryFile();
    final first = await HistoryStore.open(file);
    const command = CommandSendMessage(target: '#general', text: 'hello');
    Future<int> send() async => (await first.write.addSend(
      general,
      Keeping.saved,
      timeMs: 10,
      command: command,
    ))!;
    final confirmed = await send();
    await first.write.removeSend(confirmed);
    final unfinished = await send();
    expect(unfinished, isNot(confirmed));
    await first.closeForAll();

    final second = await openHistory(file);
    await second.write.failUnfinishedSends('stopped');
    final pending = (await second.read.sends(general)).single;
    expect(pending.id, unfinished);
    expect(pending.failure, 'stopped');
    expect(pending.command.toJson(), command.toJson());
  });

  test('a failed cleanup of the journal is not a failed save', () async {
    final isolate = DriftIsolate.inCurrent(
      () =>
          NativeDatabase.memory(setup: setUpHistory)
              .interceptWith(_NoCheckpoint()),
    );
    final database = HistoryDatabase(await isolate.connect());
    addTearDown(database.close);
    final writer = HistoryWriter(database, isInMemory: false);
    final changes = await writer.apply([
      ChatWrites(general, Keeping.saved, messages: [said('hello', at: 10)]),
    ], applyEdit: applyEdit);
    expect(changes.single.added, hasLength(1));
  });

  test('a confirmed message is saved and no longer pending at once', () async {
    final store = await openHistory();
    Future<int> send() async => (await store.write.addSend(
      general,
      Keeping.saved,
      timeMs: 10,
      command: const CommandSendMessage(target: '#general', text: 'hello'),
    ))!;
    final confirmed = await send();
    final other = await send();
    await store.save(
      [said('hello', at: 11, own: true)],
      confirmed: [confirmed],
    );
    expect(await store.texts(), ['hello']);
    expect((await store.read.sends(general)).single.id, other);
    await store.save([], confirmed: [other], keeping: Keeping.historyOff);
    expect(await store.read.sends(general), isEmpty);
  });

  group('a renamed channel', () {
    const renamed = (network: network, target: '#lounge');

    test('keeps its history', () async {
      final store = await openHistory();
      await store.save([said('hello', at: 10)]);
      await store.write.renameChat(general, '#lounge');
      expect(await store.texts(renamed), ['hello']);
      expect(await store.texts(), isEmpty);
      final found = await store.read.search(const HistorySearch(text: 'hello'));
      expect(found.hits.single.chat, renamed);
    });

    test('leaves a history that already has the new name alone', () async {
      final store = await openHistory();
      await store.save([said('old', at: 10)]);
      await store.save([said('there', at: 10)], chat: renamed);
      await store.write.renameChat(general, '#lounge');
      expect(await store.texts(), ['old']);
      expect(await store.texts(renamed), ['there']);
    });
  });

  group('clearing', () {
    const other = (network: network, target: '#other');
    const elsewhere = (
      network: (
        address: 'other.example.org:6697',
        login: 'ada',
        bouncerNetwork: '',
      ),
      target: '#general',
    );

    Future<HistoryStore> filled() async {
      final store = await openHistory();
      for (final chat in [general, other, elsewhere]) {
        await store.save([said('apple', at: 10)], chat: chat);
        await store.write.markRead(chat, Keeping.saved, 5);
      }
      return store;
    }

    test('one chat keeps its read position and the other chats', () async {
      final store = await filled();
      await store.write.clearChat(general);
      expect(await store.texts(), isEmpty);
      expect(await store.texts(other), ['apple']);
      final summaries = await store.read.summaries(network);
      expect(summaries.map((chat) => chat.readMs), [5, 5]);
    });

    test('one network forgets it and keeps the others', () async {
      final store = await filled();
      await store.write.clearServer(network);
      expect(await store.read.summaries(network), isEmpty);
      expect(await store.texts(elsewhere), ['apple']);
    });

    test('everything leaves a history that works', () async {
      final store = await filled();
      await store.write.clearEverything();
      expect(await store.read.messageCount(), 0);
      await store.save([said('pear', at: 10, msgid: 'a')]);
      await store.write.clearChat(general);
      expect(await store.read.messageCount(), 0);
    });
  });

  group('limits', () {
    test('an age limit deletes what is older', () async {
      final store = await openHistory();
      await store.save([said('old', at: 10), said('new', at: 20)]);
      await store.write.trim(oldestMs: 15);
      expect(await store.texts(), ['new']);
    });

    test('a size limit deletes the oldest messages of all chats', () async {
      final store = await openHistory();
      const other = (network: network, target: '#other');
      for (final (index, chat) in [general, other].indexed) {
        await store.save([
          for (var i = 0; i < 3000; i++)
            said('message $i ${'x' * 200}', at: i * 2 + index),
        ], chat: chat);
      }
      final limit = await store.read.usedBytes() ~/ 2;
      await store.write.trim(mostBytes: limit);
      expect(await store.read.usedBytes(), lessThanOrEqualTo(limit));
      final here = (await store.read.range(general))!;
      final there = (await store.read.range(other))!;
      expect(here.toMs, 5998);
      expect(here.fromMs, greaterThan(1000));
      expect((here.fromMs - there.fromMs).abs(), lessThan(10));
    });
  });
}

class _NoCheckpoint extends QueryInterceptor {
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => statement.contains('wal_checkpoint')
      ? throw StateError('no checkpoint')
      : executor.runSelect(statement, args);
}
