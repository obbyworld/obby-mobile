import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';

import 'history_fixture.dart';

void main() {
  Future<HistoryStore> withMessages(Iterable<int> times) async {
    final store = await openHistory();
    await store.save([
      for (final time in times) said('m$time', at: time, msgid: 'id$time'),
    ]);
    return store;
  }

  List<String> named(Iterable<int> times) => [for (final t in times) 'm$t'];
  Iterable<int> between(int first, int last) =>
      Iterable.generate(last - first + 1, (i) => first + i);

  group('a window', () {
    test('of a chat we know nothing about is empty', () async {
      final store = await openHistory();
      final window = await store.read.window(general);
      expect(window.messages, isEmpty);
      expect(window.older, isA<NothingSaved>());
    });

    test('opens at the newest message', () async {
      final store = await withMessages(between(1, 50));
      final window = await store.read.window(general, limit: 10);
      expect(window.texts, named(between(41, 50)));
      expect(window.older, isA<MoreSaved>());
      expect(window.newer, isA<NothingSaved>());
    });

    test('opens around a message, and there when it is gone', () async {
      final store = await withMessages(between(1, 50));
      final place = await store.read.placeOf(general, 'id25');
      final window = await store.read.window(general, at: place, limit: 11);
      expect(window.texts, named(between(20, 30)));
      final gone = (timeMs: place!.timeMs, id: place.id + 1000);
      final near = await store.read.window(general, at: gone, limit: 11);
      expect(near.texts, named(between(21, 31)));
      expect(await store.read.placeOf(general, 'unknown'), isNull);
    });

    test('opens at the first message of a date', () async {
      final store = await withMessages([10, 20, 30, 40]);
      final place = await store.read.placeFrom(general, 25);
      expect(place!.timeMs, 30);
      expect(await store.read.placeFrom(general, 41), isNull);
    });

    test('opens at the first unread message from someone else', () async {
      final store = await withMessages(between(1, 10));
      await store.save([said('mine', at: 11, own: true)]);
      await store.save([
        said('', at: 12, kind: const MessageKindJoin(netjoin: false)),
        said('unread', at: 13),
      ]);
      expect(await store.read.firstUnread(general), isNull);
      await store.write.markRead(general, 10);
      expect((await store.read.firstUnread(general))!.timeMs, 13);
      await store.write.markRead(general, 13);
      expect(await store.read.firstUnread(general), isNull);
    });
  });

  test('unread are the newest that weigh enough', () async {
    final store = await openHistory();
    expect(
      (await store.read.unread(general, weight: 1, limit: 9)).messages,
      isEmpty,
    );
    await store.save([
      said('mention', at: 1, mentionsMe: true),
      said('own', at: 2, own: true),
      said('ignored', at: 3, ignored: true),
      said('chatter', at: 4),
      said('another mention', at: 5, mentionsMe: true),
      said('more', at: 6),
    ]);
    Future<List<String>> unread({int weight = 1, int limit = 9}) async => [
      for (final saved in (await store.read.unread(
        general,
        weight: weight,
        limit: limit,
      )).messages)
        saved.message.text,
    ];
    expect(await unread(limit: 2), ['more', 'another mention']);
    expect(await unread(weight: 2), ['another mention', 'mention']);
    await store.write.markRead(general, 4);
    expect(await unread(), ['more', 'another mention']);
    expect((await store.read.unread(general, weight: 1, limit: 9)).readMs, 4);
  });

  test('pages neither skip nor repeat messages of one moment', () async {
    final store = await openHistory();
    await store.save([for (var i = 0; i < 20; i++) said('m$i', at: 5)]);
    final last = await store.read.window(general, limit: 7);
    final middle = await store.read.before(
      general,
      last.messages.first.place,
      limit: 7,
    );
    final first = await store.read.before(
      general,
      middle.messages.first.place,
      limit: 7,
    );
    expect(
      [...first.texts, ...middle.texts, ...last.texts],
      [for (var i = 0; i < 20; i++) 'm$i'],
    );
    expect(first.older, isA<NothingSaved>());
    final after = await store.read.after(
      general,
      first.messages.last.place,
      limit: 7,
    );
    expect(after.texts, middle.texts);
    expect(after.newer, isA<MoreSaved>());
  });

  group('a gap', () {
    Future<HistoryStore> gappy() async {
      final store = await withMessages([10, 20]);
      await store.save(
        [
          for (final time in [50, 60])
            said('m$time', at: time, msgid: 'id$time'),
        ],
        gap: (fromMs: 20, toMs: 50),
      );
      return store;
    }

    test('ends the messages on both sides', () async {
      final store = await gappy();
      final newest = await store.read.window(general);
      expect(newest.texts, ['m50', 'm60']);
      expect((newest.older as MissingHere).gap, const HistoryGap(20, 50));
      final oldest = await store.read.window(
        general,
        at: await store.read.placeOf(general, 'id10'),
      );
      expect(oldest.texts, ['m10', 'm20']);
      expect(oldest.newer, isA<MissingHere>());
    });

    test('shrinks as the server fills it, then closes', () async {
      final store = await gappy();
      await store.save(
        [said('m40', at: 40, msgid: 'id40', historical: true)],
        page: (covered: (fromMs: 40, toMs: 50), isEmpty: false),
      );
      final shrunk = await store.read.window(general);
      expect(shrunk.texts, ['m40', 'm50', 'm60']);
      expect((shrunk.older as MissingHere).gap, const HistoryGap(20, 40));
      await store.save(
        [said('m30', at: 30, msgid: 'id30', historical: true)],
        page: (covered: (fromMs: 20, toMs: 40), isEmpty: false),
      );
      expect(await store.texts(), named([10, 20, 30, 40, 50, 60]));
    });

    test('the server cannot fill is read across and pointed out', () async {
      final store = await gappy();
      await store.save(
        [],
        page: (covered: (fromMs: 20, toMs: 50), isEmpty: true),
      );
      final window = await store.read.window(general);
      expect(window.texts, named([10, 20, 50, 60]));
      expect(window.lost, const [HistoryGap(20, 50, isLost: true)]);
    });

    test('opens between saved messages and a page far from them', () async {
      final store = await withMessages([100, 110]);
      await store.save(
        [said('m10', at: 10, historical: true)],
        page: (covered: (fromMs: 10, toMs: 20), isEmpty: false),
      );
      final window = await store.read.window(general);
      expect(window.texts, ['m100', 'm110']);
      expect((window.older as MissingHere).gap, const HistoryGap(20, 100));
    });
  });

  test('the counts by day cover the whole chat', () async {
    final store = await openHistory();
    int at(int day, int hour) =>
        DateTime(2026, 3, day, hour).millisecondsSinceEpoch;
    await store.save([
      said('late', at: at(1, 23)),
      said('early', at: at(2, 0)),
      said('noon', at: at(2, 12)),
      said('after a quiet day', at: at(4, 12)),
      said('from no calendar', at: 1 << 60),
    ]);
    expect(await store.read.days(general), [
      for (final (day, messages, first, last) in [
        (1, 1, 23, 23),
        (2, 2, 0, 12),
        (4, 1, 12, 12),
      ])
        (
          day: DateTime(2026, 3, day),
          messages: messages,
          firstMs: at(day, first),
          lastMs: at(day, last),
        ),
    ]);
  });
}
