import 'package:drift/drift.dart';
import 'package:obby_mobile/data/db/history_database.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';

/// Reads the saved history, at the same cost however long it is.
final class HistoryReader {
  new(this._db);

  final HistoryDatabase _db;

  static const _endOfTime = 0x7fffffffffffffff;

  /// The messages around [anchor], or null when that message is not saved.
  Future<HistoryWindow?> window(
    ChatKey chat, {
    HistoryAnchor anchor = const NewestAnchor(),
    int limit = 100,
  }) => _snapshot(() async {
    final row = await _db.findChat(chat);
    final middle = row == null ? null : await _messageAt(row, anchor);
    if (row != null && middle != null) {
      final gaps = await _db.readGaps(row.id);
      final before = limit ~/ 2;
      final older = await _older(row.id, gaps, middle.place, before);
      final newer = await _newer(
        row.id,
        gaps,
        middle.place,
        limit - before - 1,
      );
      return _windowOf(
        [...older.messages, middle, ...newer.messages],
        older.edge,
        newer.edge,
        gaps,
        anchor: middle,
      );
    }
    switch (anchor) {
      case MessageAnchor() || MsgidAnchor():
        return null;
      case NewestAnchor() || TimeAnchor() || UnreadAnchor():
        return row == null
            ? HistoryWindow.nothing
            : await _newestWindow(row.id, limit);
    }
  });

  /// The messages just before [place].
  Future<HistoryWindow> before(
    ChatKey chat,
    MessagePlace place, {
    int limit = 100,
  }) => _snapshot(() async {
    final row = await _db.findChat(chat);
    if (row == null) return HistoryWindow.nothing;
    final gaps = await _db.readGaps(row.id);
    final (:messages, :edge) = await _older(row.id, gaps, place, limit);
    return _windowOf(messages, edge, const MoreSaved(), gaps);
  });

  /// The messages just after [place].
  Future<HistoryWindow> after(
    ChatKey chat,
    MessagePlace place, {
    int limit = 100,
  }) => _snapshot(() async {
    final row = await _db.findChat(chat);
    if (row == null) return HistoryWindow.nothing;
    final gaps = await _db.readGaps(row.id);
    final (:messages, :edge) = await _newer(row.id, gaps, place, limit);
    return _windowOf(messages, const MoreSaved(), edge, gaps);
  });

  /// The time of the oldest and the newest message, or null without any.
  Future<TimeSpan?> range(ChatKey chat) async {
    final row = await _db.findChat(chat);
    if (row == null) return null;
    final KnownRangeResult(:oldestMs, :newestMs) = await _db
        .knownRange(row.id)
        .getSingle();
    if (oldestMs == null || newestMs == null) return null;
    return (fromMs: oldestMs, toMs: newestMs);
  }

  /// The number of messages on each day of the reader's calendar that has any.
  Future<List<DayCount>> days(ChatKey chat) async {
    final row = await _db.findChat(chat);
    if (row == null) return const [];
    return [
      for (final MessagesPerDayResult(:day, :messages)
          in await _db.messagesPerDay(row.id).get())
        // SQLite gives no day for a time outside the years 0 to 9999.
        if (day != null) (day: DateTime.parse(day), messages: messages!),
    ];
  }

  /// Read position and unread counts of every saved chat of a network.
  Future<List<ChatSummary>> summaries(NetworkKey network) async {
    final id = await _db.networkIdOf(network);
    return id == null ? const [] : await _db.chatSummaries(id).get();
  }

  /// Our own messages the server has not confirmed, in the order we sent them.
  Future<List<PendingSend>> sends(ChatKey chat) async {
    final row = await _db.findChat(chat);
    return row == null ? const [] : await _db.sendsOf(row.id).get();
  }

  Future<int> messageCount() => _db.messageCount().getSingle();

  /// What the messages take up on the disk.
  Future<int> usedBytes() => _db.usedBytes();

  /// Finds messages, newest first. Pass the last page's `next` for more.
  Future<SearchPage> search(
    HistorySearch search, {
    MessagePlace? from,
    int limit = 50,
  }) => _snapshot(() async {
    int? chat;
    int? network;
    switch (search.scope) {
      case EverywhereScope():
        break;
      case NetworkScope(network: final key):
        network = await _db.networkIdOf(key);
        if (network == null) return const SearchPage([]);
      case ChatScope(chat: final key):
        chat = (await _db.findChat(key))?.id;
        if (chat == null) return const SearchPage([]);
    }
    final condition = indexConditionOf(search, chat: chat, network: network);
    if (condition == null) return const SearchPage([]);

    final rows = await _db
        .customSelect(
          _searchSql(
            usesIndex: condition.isNotEmpty,
            isRare: condition.isNotEmpty && await _isRare(condition),
          ),
          variables: [
            Variable(search.fromMs ?? 0),
            Variable(search.beforeMs ?? _endOfTime),
            Variable(from?.timeMs ?? _endOfTime),
            Variable(from?.id ?? _endOfTime),
            Variable(limit + 1),
            if (condition.isNotEmpty) Variable(condition),
          ],
        )
        .get();
    final hits = [
      for (final row in rows.take(limit))
        SearchHit((
          network: (
            address: row.read('address'),
            login: row.read('login'),
            bouncerNetwork: row.read('bouncer_network'),
          ),
          target: row.read('target'),
        ), _db.messages.map(row.data)),
    ];
    return SearchPage(
      hits,
      next: rows.length > limit ? hits.last.message.place : null,
    );
  });

  // Up to this many matches, sorting them beats walking back through time.
  static const _mostRareMatches = 2000;

  Future<bool> _isRare(String condition) async {
    final row = await _db
        .customSelect(
          'SELECT count(*) AS matches FROM (SELECT 1 FROM message_index '
          'WHERE message_index MATCH ?1 LIMIT $_mostRareMatches)',
          variables: [Variable(condition)],
        )
        .getSingle();
    return row.read<int>('matches') < _mostRareMatches;
  }

  /// SQLite cannot tell a rare word from a common one, so we choose for it. We
  /// sort a few matches, and for many we walk back through time until the page
  /// is full.
  static String _searchSql({required bool usesIndex, required bool isRare}) {
    final source = switch ((usesIndex, isRare)) {
      (true, true) =>
        'message_index CROSS JOIN messages m ON m.id = message_index.rowid '
            'WHERE message_index MATCH ?6 AND',
      (true, false) =>
        'messages m INDEXED BY messages_by_time WHERE +m.id IN '
            '(SELECT rowid FROM message_index WHERE message_index MATCH ?6) '
            'AND',
      (false, _) => 'messages m INDEXED BY messages_by_time WHERE',
    };
    return '''
SELECT found.*, target, address, login, bouncer_network FROM (
  SELECT m.* FROM $source
    m.time_ms >= ?1 AND m.time_ms < ?2 AND m.time_ms <= ?3
    AND (m.time_ms < ?3 OR m.id < ?4)
  ORDER BY m.time_ms DESC, m.id DESC LIMIT ?5
) found
JOIN chats ON chats.id = found.chat
JOIN networks ON networks.id = chats.network
ORDER BY found.time_ms DESC, found.id DESC''';
  }

  /// Runs several reads that all see the same moment.
  Future<T> _snapshot<T>(Future<T> Function() read) =>
      _db.exclusively(() async {
        await _db.customStatement('BEGIN');
        try {
          return await read();
        } finally {
          await _db.customStatement('COMMIT');
        }
      });

  Future<SavedMessage?> _messageAt(ChatRow chat, HistoryAnchor anchor) async {
    final messages = switch (anchor) {
      NewestAnchor() => null,
      MessageAnchor(:final id) => _db.messageAt(chat.id, id),
      MsgidAnchor(:final msgid) => _db.messageWithId(chat.id, msgid),
      TimeAnchor(:final timeMs) => _db.firstMessageFrom(chat.id, timeMs),
      UnreadAnchor() => switch (chat.readMs) {
        final readMs? => _db.firstUnreadAfter(chat.id, readMs),
        null => null,
      },
    };
    return await messages?.getSingleOrNull();
  }

  Future<HistoryWindow> _newestWindow(int chat, int limit) async {
    final newest = await _db.newestMessage(chat).getSingleOrNull();
    if (newest == null) return HistoryWindow.nothing;
    final gaps = await _db.readGaps(chat);
    final older = await _older(chat, gaps, newest.place, limit - 1);
    final newer = await _newer(chat, gaps, newest.place, 0);
    return _windowOf([...older.messages, newest], older.edge, newer.edge, gaps);
  }

  Future<({List<SavedMessage> messages, HistoryEdge edge})> _older(
    int chat,
    HistoryGaps gaps,
    MessagePlace place,
    int limit,
  ) async {
    final bound = gaps.below(place.timeMs);
    final rows = await _db
        .olderMessages(
          chat,
          bound?.floorMs ?? 0,
          place.timeMs,
          place.id,
          limit + 1,
        )
        .get();
    return (
      messages: rows.take(limit).toList().reversed.toList(),
      edge: _edgeAfter(bound?.gap, hasMore: rows.length > limit),
    );
  }

  Future<({List<SavedMessage> messages, HistoryEdge edge})> _newer(
    int chat,
    HistoryGaps gaps,
    MessagePlace place,
    int limit,
  ) async {
    final bound = gaps.above(place.timeMs);
    final rows = await _db
        .newerMessages(
          chat,
          place.timeMs,
          bound?.ceilingMs ?? _endOfTime,
          place.id,
          limit + 1,
        )
        .get();
    return (
      messages: rows.take(limit).toList(),
      edge: _edgeAfter(bound?.gap, hasMore: rows.length > limit),
    );
  }

  static HistoryEdge _edgeAfter(HistoryGap? gap, {required bool hasMore}) {
    if (hasMore) return const MoreSaved();
    return gap == null ? const NothingSaved() : MissingHere(gap);
  }

  static HistoryWindow _windowOf(
    List<SavedMessage> messages,
    HistoryEdge older,
    HistoryEdge newer,
    HistoryGaps gaps, {
    SavedMessage? anchor,
  }) => HistoryWindow(
    messages: messages,
    older: older,
    newer: newer,
    anchor: anchor,
    lost: messages.isEmpty
        ? const []
        : gaps.lostIn((
            fromMs: messages.first.place.timeMs,
            toMs: messages.last.place.timeMs,
          )),
  );
}
