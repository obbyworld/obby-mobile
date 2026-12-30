import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';

import 'history_fixture.dart';

void main() {
  Future<List<String>> find(HistoryStore store, HistorySearch search) async =>
      (await store.read.search(search)).texts;

  test('every word has to match, the last one from its start', () async {
    final store = await openHistory();
    await store.save([
      said('the red apple', at: 10),
      said('a red pear', at: 20),
      said('apples are RED', at: 30),
    ]);
    expect(await find(store, const HistorySearch(text: 'red app')), [
      'apples are RED',
      'the red apple',
    ]);
    expect(await find(store, const HistorySearch(text: 'app red')), isEmpty);
  });

  test('accents, formatting and scripts without spaces are found', () async {
    final store = await openHistory();
    await store.save([
      said('Crème brûlée', at: 10),
      said('\x02\x0304,01col\x0four', at: 20),
      said('今日は天気がいい', at: 30),
      said('วันนี้อากาศดี', at: 40),
    ]);
    expect(await find(store, const HistorySearch(text: 'creme brulee')), [
      'Crème brûlée',
    ]);
    expect(
      await find(store, const HistorySearch(text: 'colour')),
      hasLength(1),
    );
    expect(await find(store, const HistorySearch(text: '天気')), ['今日は天気がいい']);
    expect(await find(store, const HistorySearch(text: 'กาศ')), hasLength(1));
  });

  test('what the reader types is never an operator', () async {
    final store = await openHistory();
    await store.save([
      said('NOT a "quoted" word* OR marks : c1', at: 10),
      said('plain', at: 20),
    ]);
    for (final text in [
      '"',
      'NOT',
      'a OR',
      'word*',
      'marks : c1',
      '("quoted"',
      "'; DROP TABLE messages; --",
      'NEAR(a b)',
      '\u0000',
      '^a + -b',
      '😀',
      'a' * 100000,
      'a ' * 10000,
      'a-' * 100000,
      '天' * 100000,
    ]) {
      await find(store, HistorySearch(text: text));
    }
    expect(await find(store, const HistorySearch(text: 'NOT')), hasLength(1));
    expect(await find(store, const HistorySearch(text: 'plain OR')), isEmpty);
    expect(await find(store, const HistorySearch(text: '"')), isEmpty);
    expect(await store.count(), 2);
  });

  test('no message takes long to index', () async {
    final store = await openHistory();
    final watch = Stopwatch()..start();
    await store.save([
      said('https://example.org/${'a.' * 30000}', at: 10),
      said('https://${'a/.' * 20000}', at: 20),
      said('\x03' * 60000, at: 30),
    ]);
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('filters narrow the results, alone and together', () async {
    final store = await openHistory();
    await store.save([
      said('mine', at: 5, msgid: 'mine', own: true, by: 'ada'),
      said('see https://example.org/page', at: 10),
      said('get https://example.org/a.zip', at: 20, by: '[Eve]'),
      said('hello ada', at: 30, mentionsMe: true),
      said('sure', at: 40, mentionsMe: true, replyTo: 'mine'),
      said('hello bob', at: 50),
      said('', at: 60, kind: const MessageKindJoin(netjoin: false)),
    ]);
    expect(await find(store, const HistorySearch(hasLink: true)), [
      'get https://example.org/a.zip',
      'see https://example.org/page',
    ]);
    expect(await find(store, const HistorySearch(from: '[eve]')), hasLength(1));
    expect(await find(store, const HistorySearch(from: 'eve')), isEmpty);
    expect(await find(store, const HistorySearch(mentions: 'bob')), [
      'hello bob',
    ]);
    expect(await find(store, const HistorySearch(aboutMe: AboutMe.all)), [
      'sure',
      'hello ada',
    ]);
    expect(await find(store, const HistorySearch(aboutMe: AboutMe.replies)), [
      'sure',
    ]);
    expect(await find(store, const HistorySearch(aboutMe: AboutMe.mentions)), [
      'hello ada',
    ]);
    expect(await find(store, const HistorySearch(fromMs: 20, beforeMs: 40)), [
      'hello ada',
      'get https://example.org/a.zip',
    ]);
    expect(
      await find(store, const HistorySearch(text: 'hello', beforeMs: 40)),
      ['hello ada'],
    );
  });

  test('a search keeps to one chat or one network', () async {
    final store = await openHistory();
    const other = (network: network, target: '#other');
    const elsewhere = (
      network: (
        address: 'other.example.org:6697',
        login: 'ada',
        bouncerNetwork: '',
      ),
      target: '#general',
    );
    for (final chat in [general, other, elsewhere]) {
      await store.save([said('apple', at: 10)], chat: chat);
    }
    Future<List<ChatKey>> chats(HistorySearch search) async => [
      for (final hit in (await store.read.search(search)).hits) hit.chat,
    ];
    expect(await chats(const HistorySearch(text: 'apple')), hasLength(3));
    expect(await chats(const HistorySearch(text: 'apple', network: network)), {
      other,
      general,
    });
    expect(await chats(const HistorySearch(text: 'apple', chat: elsewhere)), [
      elsewhere,
    ]);
    const unknown = (network: network, target: '#unknown');
    expect(
      await chats(const HistorySearch(text: 'apple', chat: unknown)),
      isEmpty,
    );
  });

  test('pages hold every match once, for rare and for common words', () async {
    final store = await openHistory();
    await store.save([
      for (var i = 0; i < 2500; i++)
        said('common ${i % 50 == 0 ? 'rare ' : ''}$i', at: i ~/ 3),
    ]);
    for (final (word, matches) in [('common', 2500), ('rare', 50)]) {
      final found = <int>{};
      MessagePlace? from;
      do {
        final page = await store.read.search(
          HistorySearch(text: word),
          from: from,
          limit: 40,
        );
        expect(
          found.intersection({for (final h in page.hits) h.message.id}),
          isEmpty,
        );
        found.addAll(page.hits.map((hit) => hit.message.id));
        from = page.next;
      } while (from != null);
      expect(found, hasLength(matches));
    }
  });

  test('a deleted message is not found, not even by its sender', () async {
    final store = await openHistory();
    await store.save([said('apple', at: 10, msgid: 'a')]);
    await store.save(
      [],
      edits: [edited('a', const MessageEditRedact(by: 'op'))],
    );
    expect(await find(store, const HistorySearch(text: 'apple')), isEmpty);
    expect(await find(store, const HistorySearch(from: 'bob')), isEmpty);
  });
}
