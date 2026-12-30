import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../data/db/history_fixture.dart';

const _encrypted = MessageEncryptionEncrypted();

void main() {
  late HistoryStore disk;
  late HistoryStore memory;
  late ChatSaver saver;
  late ChatTimeline timeline;

  ChatTimeline timelineOf(ChatKey chat) => ChatTimeline(
    disk: disk,
    memory: memory,
    key: () => chat,
    casemapping: () => 'ascii',
    changes: const Stream.empty(),
    ask: (_, _) => throw UnsupportedError('there is no server'),
  );

  void setUpChat() {
    saver = ChatSaver(
      disk: disk,
      memory: memory,
      network: network,
      inMemory: {},
      casemapping: 'ascii',
      keepsHistory: true,
      mayKeep: (_) => true,
      onSaved: (_, _) {},
    );
    timeline = timelineOf(general);
    addTearDown(saver.close);
  }

  setUp(() async {
    disk = await openHistory();
    memory = await HistoryStore.openInMemory();
    addTearDown(memory.closeForAll);
    setUpChat();
  });

  void add(ChatMessage message) => saver.addMessage('#general', message);

  /// Gets a page of what lies in a gap, with both ends of it.
  Future<void> ask(MissingHere edge, List<ChatMessage> server, int most) async {
    final missing = [
      for (final message in server)
        if (message.key.timeMs >= edge.gap.afterMs &&
            message.key.timeMs <= edge.gap.beforeMs)
          message,
    ];
    final fromMs = missing.length > most
        ? missing[missing.length - most].key.timeMs
        : edge.gap.afterMs;
    saver.addPage(
      ObbyEventHistoryPage(
        target: '#general',
        messages: [
          for (final message in missing)
            if (message.key.timeMs >= fromMs) message,
        ],
        edits: const [],
        isEmpty: missing.isEmpty,
        afterMs: fromMs - 1,
        beforeMs: edge.gap.beforeMs + 1,
      ),
    );
    await saver.idle;
  }

  /// All that a reader gets who starts at the end and scrolls up. Without a
  /// [server] nothing may be missing.
  Future<List<SavedMessage>> scrollUp({
    List<ChatMessage>? server,
    int limit = 100,
  }) async {
    var window = await timeline.newest(limit: limit);
    final rows = [...window.messages];
    while (window.older is! NothingSaved) {
      if (window.older case final MissingHere edge) await ask(edge, server!, 7);
      window = await timeline.before(rows.first.place, limit: limit);
      rows.insertAll(0, window.messages);
    }
    return rows;
  }

  List<String> textsOf(List<SavedMessage> rows) => [
    for (final row in rows) row.message.text,
  ];

  for (final hasIds in [true, false]) {
    test('older messages stay when a chat is encrypted, '
        '${hasIds ? 'with' : 'without'} ids', () async {
      // Seven at a time come in the same moment.
      for (var i = 0; i < 250; i++) {
        add(said('$i', at: 1 + i ~/ 7, msgid: hasIds ? '$i' : null));
      }
      await saver.idle;
      final shown = await scrollUp();
      add(said('secret', at: 1000, encryption: _encrypted));
      add(said('plain', at: 1001));
      await saver.idle;
      final rows = await scrollUp();
      expect(textsOf(rows), [
        for (var i = 0; i < 250; i++) '$i',
        'secret',
        'plain',
      ]);
      expect(rows.take(250).map((row) => row.id), shown.map((row) => row.id));
      expect(await disk.count(), 251);
    });
  }

  test('reads on where it was when the chat goes to the memory', () async {
    for (var i = 1; i <= 900; i++) {
      add(said('$i', at: i));
    }
    await saver.idle;
    final place = (await disk.read.placeFrom(general, 300))!;
    var window = await timeline.around(place);
    add(said('secret', at: 1000, encryption: _encrypted));
    await saver.idle;
    final rows = [...window.messages];
    while (window.newer is! NothingSaved) {
      window = await timeline.after(rows.last.place);
      rows.addAll(window.messages);
    }
    expect(textsOf(rows), [for (var i = 250; i <= 900; i++) '$i', 'secret']);
    expect(textsOf(await scrollUp()), hasLength(901));
  });

  test('finds the first unread message in both', () async {
    saver.markRead('#general', const ReadMarkerAt(timeMs: 1));
    for (var i = 1; i <= 300; i++) {
      add(said('$i', at: i));
    }
    add(said('secret', at: 1000, encryption: _encrypted));
    await saver.idle;
    final window = await timeline.around((await timeline.firstUnread())!);
    expect(window.texts, contains('2'));
    expect(window.older, isA<NothingSaved>());

    saver.markRead('#general', const ReadMarkerAt(timeMs: 300));
    await saver.idle;
    final place = await timeline.firstUnread();
    expect(place?.timeMs, 1000);
  });

  test('a hole that the disk could not note is still there', () async {
    final file = newHistoryFile();
    disk = await openHistory(file);
    setUpChat();
    add(said('before', at: 1));
    await saver.idle;
    final other = sqlite3.open(file.path)
      ..execute('''
        CREATE TRIGGER refuse BEFORE INSERT ON gaps
        BEGIN SELECT RAISE(ABORT, 'no'); END''');
    addTearDown(other.close);
    saver.addGap(
      const ObbyEventHistoryGap(target: '#general', afterMs: 1, beforeMs: 9),
    );
    add(said('after', at: 9));
    await saver.idle;
    final window = await timeline.newest();
    expect(window.texts, ['after']);
    expect(window.older, isA<MissingHere>());
    final past = await timeline.around((timeMs: 1, id: 0));
    expect(past.texts, ['before']);
    expect(past.newer, isA<MissingHere>());
  });

  test('the counts by day are right, wherever the messages are', () async {
    final first = DateTime(2026, 3);
    final second = DateTime(2026, 3, 2);
    final third = DateTime(2026, 3, 3);
    void say(DateTime day, int second, {MessageEncryption? encryption}) => add(
      said(
        'm',
        at: day.millisecondsSinceEpoch + second * 1000,
        encryption: encryption,
      ),
    );
    for (var i = 0; i < 150; i++) {
      say(first, i);
    }
    say(second, 1);
    await saver.idle;
    say(second, 2, encryption: _encrypted);
    say(second, 3);
    say(second, 3);
    say(third, 1, encryption: _encrypted);
    await saver.idle;
    expect(await timeline.days(), [
      (day: first, messages: 150),
      (day: second, messages: 4),
      (day: third, messages: 1),
    ]);
  });

  test('a new name takes along what is in the memory', () async {
    add(said('plain', at: 1));
    add(said('secret', at: 2, encryption: _encrypted));
    saver.renameChat('#general', '#lounge');
    await saver.idle;
    final renamed = timelineOf((network: network, target: '#lounge'));
    expect((await renamed.newest()).texts, ['plain', 'secret']);
  });

  for (var seed = 0; seed < 40; seed++) {
    test('a reader sees all of a random chat once, $seed', () async {
      final random = Random(seed);
      final hasIds = seed.isEven;
      final losesLink = seed % 4 < 2;
      final server = <ChatMessage>[];
      var now = 1000;
      ChatMessage next() {
        final text = '${server.length}';
        ChatMessage message({required bool historical}) => said(
          text,
          at: now,
          msgid: hasIds ? text : null,
          historical: historical,
          encryption: server.length % 9 == 8 ? _encrypted : null,
        );
        final live = message(historical: false);
        server.add(message(historical: true));
        return live;
      }

      for (var round = 0; round < 12; round++) {
        for (var i = random.nextInt(30); i > 0; i--) {
          now += random.nextInt(2);
          add(next());
        }
        await saver.idle;
        switch (random.nextInt(4)) {
          case 0:
            saver.keepsHistory = !saver.keepsHistory;
          case 1 when server.isNotEmpty && losesLink:
            final afterMs = now;
            for (var i = random.nextInt(20); i > 0; i--) {
              now++;
              next();
            }
            saver.addGap(
              ObbyEventHistoryGap(
                target: '#general',
                afterMs: afterMs,
                beforeMs: ++now,
              ),
            );
          case 2 when server.isNotEmpty:
            final at = server[random.nextInt(server.length)].key.timeMs;
            final place = await disk.read.placeFrom(general, at);
            if (place != null) await timeline.around(place, limit: 10);
          case _:
            await timeline.newest(limit: 1 + random.nextInt(20));
        }
      }
      add(next());
      await saver.idle;
      final texts = textsOf(
        await scrollUp(server: losesLink ? server : null, limit: 13),
      );
      expect(texts, [for (var i = 0; i < server.length; i++) '$i']);
    });
  }
}
