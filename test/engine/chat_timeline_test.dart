import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../data/db/history_fixture.dart';
import 'engine_fixture.dart';

const _encrypted = MessageEncryptionEncrypted();

void main() {
  late HistoryStore disk;
  late HistoryStore memory;
  late ChatSaver saver;
  late ChatTimeline timeline;

  ChatTimeline timelineOf(ChatKey chat) => ChatTimeline.saved(
    disk: disk,
    memory: memory,
    chat: chat,
    casemapping: 'ascii',
  );

  void setUpChat() {
    saver = ChatSaver(
      disk: disk,
      memory: memory,
      network: network,
      inMemory: {},
      casemapping: 'ascii',
      rules: rulesWith(),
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

  /// All that a reader gets who starts at the end and scrolls up.
  Future<List<SavedMessage>> scrollUp() async {
    var window = await timeline.newest();
    final rows = [...window.messages];
    while (window.older is MoreSaved) {
      window = await timeline.before(rows.first.place);
      rows.insertAll(0, window.messages);
    }
    expect(window.older, isA<NothingSaved>());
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

  test('a reader is told nothing when the files close', () async {
    for (var i = 1; i <= 300; i++) {
      add(said('$i', at: i, encryption: i == 150 ? _encrypted : null));
    }
    await saver.idle;
    var isClosed = false;
    Future<void> readOn() async {
      while (true) {
        final wasClosed = isClosed;
        await scrollUp();
        await timeline.firstUnread();
        await timeline.days();
        await timeline.sends();
        await timeline.placeOf('unknown');
        await searchBoth(memory, disk, const HistorySearch(text: '1'));
        if (wasClosed) return;
        await Future<void>.delayed(Duration.zero);
      }
    }

    final readers = [for (var i = 0; i < 20; i++) readOn()].wait;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await disk.close();
    await memory.close();
    isClosed = true;
    await readers;
    expect((await timeline.newest()).messages, isEmpty);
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

  test('a search finds what is in either store once', () async {
    for (var i = 1; i <= 120; i++) {
      add(said('apple $i', at: i, msgid: i.isEven ? '$i' : null));
    }
    await saver.idle;
    add(said('secret apple', at: 200, encryption: _encrypted));
    add(said('apple in both', at: 201));
    saver.addMessage('bob', said('apple', at: 7, encryption: _encrypted));
    await saver.idle;

    Future<List<String>> find(HistorySearch search) async {
      final found = <String>[];
      MessagePlace? from;
      do {
        final page = await searchBoth(
          memory,
          disk,
          search,
          from: from,
          limit: 30,
        );
        found.addAll(page.hits.map((hit) => hit.message.message.text));
        from = page.next;
      } while (from != null);
      return found;
    }

    final all = [
      'apple in both',
      'secret apple',
      for (var i = 120; i > 0; i--) 'apple $i',
    ];
    expect(await find(const HistorySearch(text: 'apple', chat: general)), all);
    const bob = (network: network, target: 'bob');
    expect(await find(const HistorySearch(chat: bob)), ['apple']);
    expect(
      await find(const HistorySearch(text: 'apple', network: network)),
      unorderedEquals([...all, 'apple']),
    );
  });

  test('a failed send goes from the memory when the disk refuses', () async {
    final file = newHistoryFile();
    disk = await openHistory(file);
    setUpChat();
    add(said('secret', at: 1, encryption: _encrypted));
    saver
      ..addSend(const CommandSend(id: 1, target: '#general', text: 'mine'))
      ..failSend(1, const SendFailureUnanswered());
    await saver.idle;
    final other = sqlite3.open(file.path)
      ..execute('''
        CREATE TRIGGER refuse BEFORE DELETE ON sends
        BEGIN SELECT RAISE(ROLLBACK, 'no'); END''');
    addTearDown(other.close);
    await timeline.removeSend(1);
    expect(await memory.read.sends(general), isEmpty);
    expect(await timeline.sends(), hasLength(1));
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
        BEGIN SELECT RAISE(ROLLBACK, 'no'); END''');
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
      for (final (day, messages, from, to) in [
        (first, 150, 0, 149),
        (second, 4, 1, 3),
        (third, 1, 1, 1),
      ])
        (
          day: day,
          messages: messages,
          firstMs: day.millisecondsSinceEpoch + from * 1000,
          lastMs: day.millisecondsSinceEpoch + to * 1000,
        ),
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
}
