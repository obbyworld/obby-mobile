import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:sqlite3/sqlite3.dart' show Database, sqlite3;

import '../data/db/history_fixture.dart';
import 'engine_fixture.dart';

/// Set `SEEDS=2000`, and `FROM` for the first one, to look further than the
/// few we always try.
final int _from = int.parse(Platform.environment['FROM'] ?? '0');
final int _seeds = int.parse(Platform.environment['SEEDS'] ?? '20');

enum _Step {
  say,
  loseLink,
  askForMissing,
  send,
  rename,
  toggleHistory,
  toggleMayKeep,
  toggleDisk,
  restart,
}

/// A long chat is read one message at a time.
const _patience = Timeout(Duration(minutes: 3));

typedef _Said = ({String text, int timeMs, bool isSecret, bool isOwn});

/// One chat, and next to it a plain list of what has to be shown.
final class _World {
  new(int seed)
    : _random = Random(seed),
      _hasIds = seed.isEven,
      _sharesMs = seed % 4 < 2,
      _hasSecrets = seed % 8 < 4,
      _mostAtOnce = seed % 5 == 0 ? 60 : 8 {
    _steps = [
      _Step.say,
      for (final step in _Step.values)
        if (_random.nextBool()) step,
    ];
  }

  final Random _random;
  final bool _hasIds;
  final bool _sharesMs;
  final bool _hasSecrets;
  final int _mostAtOnce;
  late final List<_Step> _steps;

  late HistoryStore _disk;
  late HistoryStore _memory;
  late ChatSaver _saver;
  late Database _file;

  /// All the server has, in order, and which of it we got.
  final List<_Said> _server = [];
  final Set<String> _got = {};
  final Set<int> _waiting = {};
  List<String> _shown = [];
  String _name = '#general';
  int _now = 1000;
  int _count = 0;
  bool _keepsHistory = true;
  SavingRules get _rules => rulesWith(keepsHistory: _keepsHistory);
  bool _mayKeep = true;
  bool _refuses = false;

  /// What happened, for the message of a test that fails.
  final List<String> log = [];

  Future<void> run() async {
    final file = newHistoryFile();
    _disk = await HistoryStore.open(file);
    _memory = await HistoryStore.openInMemory();
    _file = sqlite3.open(file.path)..execute('PRAGMA busy_timeout = 3000');
    _start();
    for (var i = 0; i < 25; i++) {
      await _do(_steps[_random.nextInt(_steps.length)]);
      await _saver.idle;
      await _check();
    }
    if (_refuses) await _refuse(false);
    await _saver.close();
    _file.close();
    await _memory.closeForAll();
    await _disk.closeForAll();
  }

  void _start() => _saver = ChatSaver(
    disk: _disk,
    memory: _memory,
    network: network,
    inMemory: {},
    casemapping: 'ascii',
    rules: _rules,
    mayKeep: (_) => _mayKeep,
    onSaved: (_, _) {},
    pauseAfterRefusal: const Duration(milliseconds: 10),
  );

  ChatKey get _chat => (network: network, target: _name);

  ChatTimeline get _timeline => ChatTimeline.saved(
    disk: _disk,
    memory: _memory,
    chat: _chat,
    casemapping: 'ascii',
  );

  Future<void> _do(_Step step) async {
    switch (step) {
      case .say:
        for (var i = _random.nextInt(_mostAtOnce); i >= 0; i--) {
          _say();
        }
      case .loseLink when _server.isNotEmpty:
        final afterMs = _now;
        for (var i = _random.nextInt(8); i > 0; i--) {
          _now++;
          _next();
        }
        log.add('lost the link at $afterMs until ${++_now}');
        _saver.addGap(
          ObbyEventHistoryGap(target: _name, afterMs: afterMs, beforeMs: _now),
        );
        _hear(_next(at: _now));
      case .askForMissing:
        var window = await _timeline.newest(limit: 5);
        while (window.older is MoreSaved) {
          window = await _timeline.before(window.messages.first.place);
        }
        if (window.older case MissingHere(:final gap)) {
          await _ask(gap, 1 + _random.nextInt(9));
        }
      case .send:
        final id = ++_count;
        _saver.addSend(CommandSend(id: id, target: _name, text: '$id'));
        _waiting.add(id);
        log.add('send $id');
        if (_random.nextBool()) {
          if (_random.nextBool()) await _saver.idle;
          _say(isOwn: true);
          _saver.confirmSend(id);
          _waiting.remove(id);
        }
      case .rename:
        final to = '#name${++_count}';
        log.add('$_name is now $to');
        _saver.renameChat(_name, to);
        _name = to;
      case .toggleHistory:
        _keepsHistory = !_keepsHistory;
        _saver.rules = _rules;
        log.add('history $_keepsHistory');
      case .toggleMayKeep:
        _mayKeep = !_mayKeep;
        log.add('may keep $_mayKeep');
      case .toggleDisk:
        await _refuse(!_refuses);
        // The pause ends, and the disk hears what it has missed.
        if (!_refuses) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      case .restart when !_refuses:
        await _saver.close();
        await _memory.closeForAll();
        _memory = await HistoryStore.openInMemory();
        _start();
        final saved = [
          for (final row in _file.select(
            'SELECT message FROM messages JOIN chats ON chats.id = chat '
            'WHERE target = ?',
            [_name],
          ))
            row['message'] as String,
        ];
        expect(saved.where((message) => message.contains('secret')), isEmpty);
        _got.removeWhere(
          (text) => !saved.any((message) => message.contains('"$text"')),
        );
        final waiting = await _disk.read.sends(_chat);
        _waiting.retainAll(waiting.map((send) => send.id));
        log.add('restart with $_got');
      case .loseLink || .restart:
    }
  }

  _Said _next({int? at, bool isOwn = false}) {
    _now = at ?? _now + (_sharesMs ? _random.nextInt(2) : 1);
    final isSecret = _hasSecrets && _random.nextInt(4) == 0;
    final said = (
      text: '${isSecret ? 'secret' : 'plain'} ${_server.length}',
      timeMs: _now,
      isSecret: isSecret,
      isOwn: isOwn,
    );
    _server.add(said);
    return said;
  }

  void _say({bool isOwn = false}) => _hear(_next(isOwn: isOwn));

  void _hear(_Said said) {
    log.add('$said');
    _got.add(said.text);
    _saver.addMessage(_name, _messageOf(said, historical: false));
  }

  ChatMessage _messageOf(_Said it, {required bool historical}) => said(
    it.text,
    at: it.timeMs,
    msgid: _hasIds ? it.text : null,
    historical: historical,
    own: it.isOwn,
    encryption: it.isSecret ? const MessageEncryptionEncrypted() : null,
  );

  /// Gets a page of what lies in a gap, with both ends of it.
  Future<void> _ask(HistoryGap gap, int most) async {
    final missing = [
      for (final said in _server)
        if (said.timeMs >= gap.afterMs && said.timeMs <= gap.beforeMs) said,
    ];
    final fromMs = missing.length > most
        ? missing[missing.length - most].timeMs
        : gap.afterMs;
    missing.removeWhere((said) => said.timeMs < fromMs);
    log.add('a page of $fromMs to ${gap.beforeMs}');
    _got.addAll(missing.map((said) => said.text));
    _saver.addPage(
      ObbyEventHistoryPage(
        target: _name,
        messages: [
          for (final said in missing) _messageOf(said, historical: true),
        ],
        edits: const [],
        isEmpty: missing.isEmpty,
        afterMs: fromMs - 1,
        beforeMs: gap.beforeMs + 1,
      ),
    );
    await _saver.idle;
  }

  Future<void> _refuse(bool refuses) async {
    // The file is locked while a write goes on.
    await _saver.idle;
    _refuses = refuses;
    log.add('the disk refuses: $refuses');
    for (final table in ['messages', 'gaps', 'sends', 'chats']) {
      for (final change in ['INSERT', 'UPDATE']) {
        _file.execute(
          refuses
              ? 'CREATE TRIGGER ${table}_$change BEFORE $change ON $table '
                    "BEGIN SELECT RAISE(ROLLBACK, 'no'); END"
              : 'DROP TRIGGER ${table}_$change',
        );
      }
    }
  }

  Future<void> _check() async {
    final rows = await _scroll(null, limit: 1 + _random.nextInt(40));
    final texts = [for (final row in rows) row.message.text];
    expect(texts, unorderedEquals(_got));
    final times = [for (final row in rows) row.place.timeMs];
    expect(times, [...times]..sort());
    // Nothing that is on the screen changes its place.
    expect(texts.where(_shown.contains), _shown.where(texts.contains));
    _shown = texts;
    final waiting = await _timeline.sends();
    expect(waiting.map((send) => send.id), unorderedEquals(_waiting));
    if (rows.isEmpty) return;

    final some = rows[_random.nextInt(rows.length)];
    final window = await _timeline.around(
      some.place,
      limit: 2 + _random.nextInt(20),
    );
    expect(window.texts, contains(some.message.text));
    final limit = 1 + _random.nextInt(20);
    final around = [
      ...await _scroll(window.messages.first.place, limit: limit),
      ...window.messages,
      ...await _scrollDown(window.messages.last.place, limit: limit),
    ];
    expect([for (final row in around) row.message.text], texts);
  }

  /// All that a reader gets who scrolls up from [from], past every gap.
  Future<List<SavedMessage>> _scroll(
    MessagePlace? from, {
    required int limit,
  }) async {
    final rows = <SavedMessage>[];
    var place = from;
    while (true) {
      final HistoryWindow(:messages, :older) = place == null
          ? await _timeline.newest(limit: limit)
          : await _timeline.before(place, limit: limit);
      rows.insertAll(0, messages);
      final next = switch (older) {
        NothingSaved() => null,
        MoreSaved() => messages.first.place,
        MissingHere(:final gap) => ChatTimeline.pastGap(gap),
      };
      if (next == null) return rows;
      expect(next, isNot(place), reason: 'this goes on for ever');
      place = next;
    }
  }

  Future<List<SavedMessage>> _scrollDown(
    MessagePlace from, {
    required int limit,
  }) async {
    final rows = <SavedMessage>[];
    var place = from;
    while (true) {
      final HistoryWindow(:messages, :newer) = await _timeline.after(
        place,
        limit: limit,
      );
      rows.addAll(messages);
      final next = switch (newer) {
        NothingSaved() => null,
        MoreSaved() => messages.last.place,
        MissingHere(:final gap) => (timeMs: gap.beforeMs, id: -1),
      };
      if (next == null) return rows;
      expect(next, isNot(place), reason: 'this goes on for ever');
      place = next;
    }
  }
}

void main() {
  for (var seed = _from; seed < _from + _seeds; seed++) {
    test('a random chat is shown as it was, $seed', () async {
      final world = _World(seed);
      try {
        await world.run();
      } finally {
        printOnFailure(world.log.join('\n'));
      }
    }, timeout: _patience);
  }
}
