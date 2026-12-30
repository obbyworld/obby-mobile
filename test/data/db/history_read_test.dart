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
      expect(window!.messages, isEmpty);
      expect(window.older, isA<NothingSaved>());
    });

    test('opens at the newest message', () async {
      final store = await withMessages(between(1, 50));
      final window = await store.read.window(general, limit: 10);
      expect(window!.texts, named(between(41, 50)));
      expect(window.older, isA<MoreSaved>());
      expect(window.newer, isA<NothingSaved>());
    });

    test('opens around a message, by row id or by msgid', () async {
      final store = await withMessages(between(1, 50));
      final byMsgid = await store.read.window(
        general,
        anchor: const MsgidAnchor('id25'),
        limit: 11,
      );
      expect(byMsgid!.texts, named(between(20, 30)));
      final byId = await store.read.window(
        general,
        anchor: MessageAnchor(byMsgid.anchor!.id),
        limit: 11,
      );
      expect(byId!.texts, byMsgid.texts);
    });

    test('of a message that is gone does not open elsewhere', () async {
      final store = await withMessages(between(1, 5));
      final window = await store.read.window(
        general,
        anchor: const MsgidAnchor('unknown'),
      );
      expect(window, isNull);
    });

    test('opens at the first message of a date', () async {
      final store = await withMessages([10, 20, 30, 40]);
      final window = await store.read.window(
        general,
        anchor: const TimeAnchor(25),
      );
      expect(window!.anchor!.message.text, 'm30');
    });

    test('opens at the first unread message from someone else', () async {
      final store = await withMessages(between(1, 10));
      await store.save([said('mine', at: 11, own: true)]);
      await store.save([
        said('', at: 12, kind: const MessageKindJoin()),
        said('unread', at: 13),
      ]);
      await store.write.markRead(general, Keeping.saved, 10);
      Future<HistoryWindow?> open() =>
          store.read.window(general, anchor: const UnreadAnchor());
      expect((await open())!.anchor!.message.text, 'unread');
      await store.write.markRead(general, Keeping.saved, 13);
      expect((await open())!.anchor, isNull);
      expect((await open())!.texts.last, 'unread');
    });
  });

  test('pages neither skip nor repeat messages of one moment', () async {
    final store = await openHistory();
    await store.save([for (var i = 0; i < 20; i++) said('m$i', at: 5)]);
    final last = await store.read.window(general, limit: 7);
    final middle = await store.read.before(
      general,
      last!.messages.first.place,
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
      expect(newest!.texts, ['m50', 'm60']);
      expect((newest.older as MissingHere).gap, const HistoryGap(20, 50));
      final oldest = await store.read.window(
        general,
        anchor: const MsgidAnchor('id10'),
      );
      expect(oldest!.texts, ['m10', 'm20']);
      expect(oldest.newer, isA<MissingHere>());
    });

    test('shrinks as the server fills it, then closes', () async {
      final store = await gappy();
      await store.save([
        said('m40', at: 40, msgid: 'id40', historical: true),
      ], page: const ServerPage((fromMs: 40, toMs: 50), isEmpty: false));
      final shrunk = await store.read.window(general);
      expect(shrunk!.texts, ['m40', 'm50', 'm60']);
      expect((shrunk.older as MissingHere).gap, const HistoryGap(20, 40));
      await store.save([
        said('m30', at: 30, msgid: 'id30', historical: true),
      ], page: const ServerPage((fromMs: 20, toMs: 40), isEmpty: false));
      expect(await store.texts(), named([10, 20, 30, 40, 50, 60]));
    });

    test('the server cannot fill is read across and pointed out', () async {
      final store = await gappy();
      await store.save(
        [],
        page: const ServerPage((fromMs: 20, toMs: 50), isEmpty: true),
      );
      final window = await store.read.window(general);
      expect(window!.texts, named([10, 20, 50, 60]));
      expect(window.lost, const [HistoryGap(20, 50, isLost: true)]);
    });

    test('opens between saved messages and a page far from them', () async {
      final store = await withMessages([100, 110]);
      await store.save([
        said('m10', at: 10, historical: true),
      ], page: const ServerPage((fromMs: 10, toMs: 20), isEmpty: false));
      final window = await store.read.window(general);
      expect(window!.texts, ['m100', 'm110']);
      expect((window.older as MissingHere).gap, const HistoryGap(20, 100));
    });
  });

  test('the range and the counts by day cover the whole chat', () async {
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
    expect(await store.read.range(general), (fromMs: at(1, 23), toMs: 1 << 60));
    expect(await store.read.days(general), [
      (day: DateTime(2026, 3), messages: 1),
      (day: DateTime(2026, 3, 2), messages: 2),
      (day: DateTime(2026, 3, 4), messages: 1),
    ]);
  });
}
