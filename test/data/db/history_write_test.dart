import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';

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

  test('the same msgid in two chats is two messages', () async {
    final store = await openHistory();
    const other = (network: network, target: '#other');
    await store.save([said('here', at: 10, msgid: 'a')]);
    await store.save([said('there', at: 10, msgid: 'a')], chat: other);
    expect(await store.texts(), ['here']);
    expect(await store.texts(other), ['there']);
  });

  test('two logins to one network never share a chat', () async {
    final store = await openHistory();
    const guest = (
      network: (address: 'irc.example.org:6697', login: ''),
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

  group('clearing', () {
    const other = (network: network, target: '#other');
    const elsewhere = (
      network: (address: 'other.example.org:6697', login: 'ada'),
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
      await store.write.clearNetwork(network);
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
