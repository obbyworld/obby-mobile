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

  /// The messages around [at], which is the first one of the newer half, or the
  /// newest messages.
  Future<HistoryWindow> window(
    ChatKey chat, {
    MessagePlace? at,
    int limit = 100,
  }) => _read(chat, (row, gaps) async {
    final place = at ?? (await _db.newestMessage(row).getSingleOrNull())?.place;
    if (place == null) return HistoryWindow.nothing;
    final before = at == null ? limit - 1 : limit ~/ 2;
    final older = await _older(row, gaps, place, before);
    final newer = await _newer(row, gaps, place, limit - before);
    return _windowOf(
      [...older.messages, ...newer.messages],
      older.edge,
      newer.edge,
      gaps,
    );
  });

  /// The messages just before [place].
  Future<HistoryWindow> before(
    ChatKey chat,
    MessagePlace place, {
    int limit = 100,
  }) => _read(chat, (row, gaps) async {
    final (:messages, :edge) = await _older(row, gaps, place, limit);
    return _windowOf(messages, edge, const MoreSaved(), gaps);
  });

  /// The messages just after [place].
  Future<HistoryWindow> after(
    ChatKey chat,
    MessagePlace place, {
    int limit = 100,
  }) => _read(chat, (row, gaps) async {
    final next = (timeMs: place.timeMs, id: place.id + 1);
    final (:messages, :edge) = await _newer(row, gaps, next, limit);
    return _windowOf(messages, const MoreSaved(), edge, gaps);
  });

  /// Where the message with this msgid is, or null when it is not saved.
  Future<MessagePlace?> placeOf(ChatKey chat, String msgid) =>
      _place(chat, (row) => _db.messageWithId(row.id, msgid));

  /// Where the first message at this time or later is.
  Future<MessagePlace?> placeFrom(ChatKey chat, int timeMs) =>
      _place(chat, (row) => _db.firstMessageFrom(row.id, timeMs));

  /// Where the first message from someone else after the read position is, or
  /// null when all are read.
  Future<MessagePlace?> firstUnread(ChatKey chat) => _place(
    chat,
    (row) => switch (row.readMs) {
      final readMs? => _db.firstUnreadAfter(row.id, readMs),
      null => null,
    },
  );

  /// The newest messages after the read position that weigh at least [weight],
  /// the newest first. All of them count while we do not know that position.
  Future<({int? readMs, List<SavedMessage> messages})> unread(
    ChatKey chat, {
    required int weight,
    required int limit,
  }) async {
    final row = await _db.findChat(chat);
    if (row == null) return (readMs: null, messages: const <SavedMessage>[]);
    final messages = await _db
        .unreadMessages(row.id, row.readMs ?? 0, weight, limit)
        .get();
    return (readMs: row.readMs, messages: messages);
  }

  /// Whether the reader ever wrote in this chat, as far as it is saved.
  Future<bool> hasOwnMessage(ChatKey chat) async {
    final row = await _db.findChat(chat);
    return row != null && await _db.hasOwnMessage(row.id).getSingle();
  }

  /// The read position and the gaps of a chat, or null when it is not here.
  Future<({int? readMs, List<HistoryGap> gaps})?> about(ChatKey chat) async {
    final row = await _db.findChat(chat);
    if (row == null) return null;
    return (readMs: row.readMs, gaps: (await _db.readGaps(row.id)).all);
  }

  /// The number of messages on each day of the reader's calendar that has any.
  Future<List<DayCount>> days(ChatKey chat) async {
    final row = await _db.findChat(chat);
    if (row == null) return const [];
    return [
      for (final MessagesPerDayResult(:day, :messages, :firstMs, :lastMs)
          in await _db.messagesPerDay(row.id).get())
        // SQLite gives no day for a time outside the years 0 to 9999.
        if (day != null)
          (
            day: DateTime.parse(day),
            messages: messages!,
            firstMs: firstMs!,
            lastMs: lastMs!,
          ),
    ];
  }

  /// The number of messages at each time of a [day] that has any.
  Future<Map<int, int>> timesOn(ChatKey chat, DateTime day) async {
    final row = await _db.findChat(chat);
    if (row == null) return const {};
    final times = await _db
        .messagesPerTime(
          row.id,
          day.millisecondsSinceEpoch,
          DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch,
        )
        .get();
    return {
      for (final MessagesPerTimeResult(:timeMs, :messages) in times)
        timeMs: messages,
    };
  }

  /// Read position and unread counts of every saved chat of a network.
  Future<List<ChatSummary>> summaries(NetworkKey network) async {
    final id = await _db.networkIdOf(network);
    return id == null ? const [] : await _db.chatSummaries(id).get();
  }

  /// Until when we know everybody who wrote to us, or null.
  Future<int?> caughtUpMs(NetworkKey network) async => await _db
      .caughtUpMs(network.address, network.login, network.bouncerNetwork)
      .getSingleOrNull();

  /// Our own messages the server has not confirmed, in the order we sent them.
  Future<List<PendingSend>> sends(ChatKey chat) async {
    final row = await _db.findChat(chat);
    return row == null ? const [] : await _db.sendsOf(row.id).get();
  }

  /// What the messages take up on the disk.
  Future<int> usedBytes() => _db.usedBytes();

  /// Finds messages, newest first. Pass the last page's `next` for more.
  Future<SearchPage> search(
    HistorySearch search, {
    MessagePlace? from,
    int limit = 50,
  }) => _snapshot(() async {
    final chat = switch (search.chat) {
      final key? => (await _db.findChat(key))?.id,
      null => null,
    };
    final network = switch (search.network) {
      final key? => await _db.networkIdOf(key),
      null => null,
    };
    if ((search.chat != null && chat == null) ||
        (search.network != null && network == null)) {
      return _nothingFound;
    }
    final condition = indexConditionOf(search, chat: chat, network: network);
    if (condition == null) return _nothingFound;

    final rows = await _db
        .customSelect(
          _searchSql(usesIndex: condition.isNotEmpty),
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
        (
          chat: (
            network: (
              address: row.read<String>('address'),
              login: row.read<String>('login'),
              bouncerNetwork: row.read<String>('bouncer_network'),
            ),
            target: row.read<String>('target'),
          ),
          message: _db.messages.map(row.data),
        ),
    ];
    return (
      hits: hits,
      next: rows.length > limit ? hits.last.message.place : null,
    );
  });

  static const SearchPage _nothingFound = (hits: [], next: null);

  /// Walks back through time until the page is full. SQLite would sort all
  /// matches of a common word if we let it choose.
  static String _searchSql({required bool usesIndex}) =>
      '''
SELECT found.*, target, address, login, bouncer_network FROM (
  SELECT m.* FROM messages m INDEXED BY messages_by_time
  WHERE m.time_ms >= ?1 AND m.time_ms < ?2 AND m.time_ms <= ?3
    AND (m.time_ms < ?3 OR m.id < ?4)
    ${usesIndex ? _isInIndex : ''}
  ORDER BY m.time_ms DESC, m.id DESC LIMIT ?5
) found
JOIN chats ON chats.id = found.chat
JOIN networks ON networks.id = chats.network
ORDER BY found.time_ms DESC, found.id DESC''';

  static const _isInIndex =
      'AND +m.id IN '
      '(SELECT rowid FROM message_index WHERE message_index MATCH ?6)';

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

  Future<HistoryWindow> _read(
    ChatKey chat,
    Future<HistoryWindow> Function(int row, HistoryGaps gaps) read,
  ) => _snapshot(() async {
    final row = (await _db.findChat(chat))?.id;
    if (row == null) return HistoryWindow.nothing;
    return await read(row, await _db.readGaps(row));
  });

  Future<MessagePlace?> _place(
    ChatKey chat,
    Selectable<SavedMessage>? Function(ChatRow row) find,
  ) async {
    final row = await _db.findChat(chat);
    if (row == null) return null;
    return (await find(row)?.getSingleOrNull())?.place;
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
    HistoryGaps gaps,
  ) => HistoryWindow(
    messages: messages,
    older: older,
    newer: newer,
    lost: messages.isEmpty
        ? const []
        : gaps.lostIn((
            fromMs: messages.first.place.timeMs,
            toMs: messages.last.place.timeMs,
          )),
  );
}
