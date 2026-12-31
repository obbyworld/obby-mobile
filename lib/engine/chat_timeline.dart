import 'dart:math';

import 'package:collection/collection.dart';
import 'package:drift/isolate.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';

/// What the disk has, or null when it cannot be read or was closed.
Future<T?> ifReadable<T>(Future<T?> read) async {
  try {
    return await ifOpen(read);
  } on DriftRemoteException {
    return null;
  }
}

/// The same for the memory, which can always be read until it is closed.
Future<T?> ifOpen<T>(Future<T?> read) async {
  try {
    return await read;
  } on HistoryClosedException {
    return null;
  }
}

/// Searches both stores. What is in the two of them is found once.
Future<SearchPage> searchBoth(
  HistoryStore memory,
  HistoryStore disk,
  HistorySearch search, {
  MessagePlace? from,
  int limit = 50,
}) async {
  final pages = [
    for (final store in [memory, disk])
      ?await ifReadable(store.read.search(search, from: from, limit: limit)),
  ];
  final all = [for (final page in pages) ...page.hits]
    ..sort((a, b) => _compare(b.message.place, a.message.place));
  final seen = <Object>{};
  final hits = [
    for (final hit in all)
      if (hit.message.message
          case ChatMessage(:final key, :final msgid, :final sender, :final text)
          when seen.add((hit.chat, key.timeMs, msgid, sender, text)))
        hit,
  ];
  final hasMore = hits.length > limit || pages.any((page) => page.next != null);
  final shown = hits.take(limit).toList();
  return (hits: shown, next: hasMore ? shown.last.message.place : null);
}

int _compare(MessagePlace a, MessagePlace b) =>
    a.timeMs == b.timeMs ? a.id - b.id : a.timeMs - b.timeMs;

/// All we know of what was said in one chat.
///
/// A chat that is on the disk alone is read from there. Any other is read from
/// the memory, and the disk fills in what is missing there, as a server would.
/// A message has the same id in both. A disk that cannot be read counts as
/// empty.
final class ChatTimeline {
  new({
    required this._disk,
    required this._memory,
    required this._key,
    required this._casemapping,
    required this._changes,
    required this._ask,
  });

  /// Only what is saved, without a server to ask.
  new saved({
    required this._disk,
    required this._memory,
    required ChatKey chat,
    required String casemapping,
  }) : _key = (() => chat),
       _casemapping = (() => casemapping),
       _changes = const Stream.empty(),
       _ask = ((_, _) => throw UnsupportedError('there is no server'));

  final HistoryStore _disk;
  final HistoryStore _memory;

  /// Another account has another history, and the same chat to a reader.
  final ChatKey Function() _key;
  final String Function() _casemapping;
  final Stream<ChatChanges> _changes;
  final Future<ObbyEvent> Function(HistoryRange range, int limit) _ask;

  static const MessagePlace _end = (
    timeMs: 0x7fffffffffffffff,
    id: 0x7fffffffffffffff,
  );

  /// The messages that were added or edited, some of which you may not show.
  /// Without any, a waiting message, the read position or a gap changed.
  Stream<ChatChanges> get changes =>
      _changes.where((change) => change.chat == _key());

  Future<HistoryWindow> newest({int limit = 100}) =>
      _read(null, (history, chat) => history.window(chat, limit: limit));

  /// The messages around [place], which is the first one of the newer half.
  Future<HistoryWindow> around(MessagePlace place, {int limit = 100}) => _read(
    place,
    (history, chat) => history.window(chat, at: place, limit: limit),
  );

  /// Where to read on [before] a gap that the server cannot fill.
  static MessagePlace pastGap(HistoryGap gap) =>
      (timeMs: gap.afterMs, id: _end.id);

  /// The messages before [gap], which can follow right after another gap.
  Future<HistoryWindow> beforeGap(HistoryGap gap) async {
    final past = await before(pastGap(gap));
    final older = past.older;
    return past.messages.isEmpty && older is MissingHere
        ? await beforeGap(older.gap)
        : past;
  }

  /// The messages after [gap], which can lead right to another gap.
  Future<HistoryWindow> afterGap(HistoryGap gap) async {
    final past = await after((timeMs: gap.beforeMs, id: -1));
    final newer = past.newer;
    return past.messages.isEmpty && newer is MissingHere
        ? await afterGap(newer.gap)
        : past;
  }

  /// The messages just before [place].
  Future<HistoryWindow> before(MessagePlace place, {int limit = 100}) => _read(
    place,
    (history, chat) => history.before(chat, place, limit: limit),
  );

  /// The messages just after [place].
  Future<HistoryWindow> after(MessagePlace place, {int limit = 100}) =>
      _read(place, (history, chat) => history.after(chat, place, limit: limit));

  /// Asks the server for more. Ends with an [ObbyEventHistoryPage] once it is
  /// saved, or with an [ObbyEventHistoryFailed]. A [range] that makes no sense
  /// is an error.
  Future<ObbyEvent> ask(HistoryRange range, {int limit = 100}) =>
      _ask(range, limit);

  /// Where the message with this msgid is, or null when we do not have it.
  Future<MessagePlace?> placeOf(String msgid) async =>
      await ifOpen(_memory.read.placeOf(_key(), msgid)) ??
      await ifReadable(_disk.read.placeOf(_key(), msgid));

  /// Where the first message from someone else after the read position is, or
  /// null when all are read.
  Future<MessagePlace?> firstUnread() async {
    final inMemory = await ifOpen(_memory.read.firstUnread(_key()));
    final onDisk = await ifReadable(_disk.read.firstUnread(_key()));
    if (inMemory == null || onDisk == null) return inMemory ?? onDisk;
    return inMemory.timeMs <= onDisk.timeMs ? inMemory : onDisk;
  }

  /// The number of messages on each day of the reader's calendar that has any.
  Future<List<DayCount>> days() async {
    final chat = _key();
    final days = {
      for (final count
          in await ifReadable(_disk.read.days(chat)) ?? const <DayCount>[])
        count.day: count,
    };
    for (final count
        in await ifOpen(_memory.read.days(chat)) ?? const <DayCount>[]) {
      final DayCount(:day, :firstMs, :lastMs) = count;
      final onDisk = days[day];
      // Some are in both, at the same time in each.
      days[day] = onDisk == null
          ? count
          : (
              day: day,
              messages: mergeMaps<int, int>(
                await ifReadable(_disk.read.timesOn(chat, day)) ??
                    const <int, int>{},
                await ifOpen(_memory.read.timesOn(chat, day)) ??
                    const <int, int>{},
                value: max,
              ).values.sum,
              firstMs: min(onDisk.firstMs, firstMs),
              lastMs: max(onDisk.lastMs, lastMs),
            );
    }
    return days.values.sortedBy((count) => count.day);
  }

  /// Our own messages the server has not confirmed, in the order we sent them.
  Future<List<PendingSend>> sends() async => {
    for (final store in [_disk, _memory])
      for (final send
          in await ifReadable(store.read.sends(_key())) ??
              const <PendingSend>[])
        send.id: send,
  }.values.toList()..sort((a, b) => a.id.compareTo(b.id));

  /// Removes one of [sends] that failed.
  Future<void> removeSend(int id) async {
    for (final store in [_disk, _memory]) {
      // A disk that refuses keeps it, and so [sends] still has it.
      await ifReadable(store.write.removeSend(id));
    }
  }

  Future<HistoryWindow> _read(
    MessagePlace? at,
    Future<HistoryWindow> Function(HistoryReader history, ChatKey chat) read,
  ) async => await ifOpen(_readBoth(at, read)) ?? HistoryWindow.nothing;

  Future<HistoryWindow> _readBoth(
    MessagePlace? at,
    Future<HistoryWindow> Function(HistoryReader history, ChatKey chat) read,
  ) async {
    final chat = _key();
    if (await _memory.read.about(chat) == null) {
      return await _fromDisk(read(_disk.read, chat));
    }
    if (at != null && !await _isInMemory(chat, at)) {
      final HistoryWindow(:messages) = await _fromDisk(
        _disk.read.window(chat, at: at),
      );
      if (messages.isNotEmpty) await _copy(chat, messages);
    }
    while (true) {
      final window = await read(_memory.read, chat);
      final HistoryWindow(:messages, :lost) = window;
      final older = await _fillBefore(
        chat,
        messages.firstOrNull?.place ?? at ?? _end,
        window.older,
      );
      final newer = await _fillAfter(
        chat,
        messages.lastOrNull?.place ?? at ?? _end,
        window.newer,
      );
      if (older != null && newer != null) {
        return HistoryWindow(
          messages: messages,
          older: older,
          newer: newer,
          lost: lost,
        );
      }
    }
  }

  Future<bool> _isInMemory(ChatKey chat, MessagePlace place) async {
    final near = await _memory.read.window(chat, at: place, limit: 2);
    return near.messages.any((message) => message.id == place.id);
  }

  /// Copies what the disk has before [place], and returns null when the memory
  /// is worth another look. Otherwise returns what really lies there.
  Future<HistoryEdge?> _fillBefore(
    ChatKey chat,
    MessagePlace place,
    HistoryEdge edge,
  ) async {
    if (edge is MoreSaved) return edge;
    if (edge is MissingHere) {
      // The disk may not know of the gap when it does not know this message.
      final known = await ifReadable(_disk.read.placeFrom(chat, place.timeMs));
      if (known?.timeMs != place.timeMs) return edge;
    }
    var from = place;
    while (true) {
      final HistoryWindow(:messages, :older) = await _fromDisk(
        _disk.read.before(chat, from),
      );
      if (messages.isNotEmpty) {
        from = messages.first.place;
        final isNew = await _copy(
          chat,
          messages,
          toMs: place == _end ? null : place.timeMs,
        );
        final closesGap =
            edge is MissingHere && from.timeMs <= edge.gap.afterMs;
        if (isNew || closesGap) return null;
      }
      switch (older) {
        case MoreSaved():
          break;
        // What only the disk misses came after the chat was copied, so the
        // memory has it.
        case MissingHere(:final gap) when edge is NothingSaved:
          from = pastGap(gap);
        case MissingHere(:final gap):
          return _both((edge as MissingHere).gap, gap);
        case NothingSaved():
          return edge;
      }
    }
  }

  /// The same for what comes after [place], where the memory only misses what
  /// it has a gap for.
  Future<HistoryEdge?> _fillAfter(
    ChatKey chat,
    MessagePlace place,
    HistoryEdge edge,
  ) async {
    if (edge is! MissingHere) return edge;
    var from = (timeMs: place.timeMs, id: -1);
    while (true) {
      final HistoryWindow(:messages, :newer) = await _fromDisk(
        _disk.read.after(chat, from),
      );
      if (messages.isNotEmpty) {
        from = messages.last.place;
        final isNew = await _copy(chat, messages, fromMs: place.timeMs);
        if (isNew || from.timeMs >= edge.gap.beforeMs) return null;
      }
      switch (newer) {
        case MoreSaved():
          break;
        case MissingHere(:final gap):
          return _both(edge.gap, gap);
        case NothingSaved():
          return edge;
      }
    }
  }

  /// What is missing in both. Each can have messages in the other's gap.
  static MissingHere _both(HistoryGap one, HistoryGap other) => MissingHere(
    HistoryGap(
      max(one.afterMs, other.afterMs),
      min(one.beforeMs, other.beforeMs),
    ),
  );

  static Future<HistoryWindow> _fromDisk(Future<HistoryWindow> read) async =>
      await ifReadable(read) ?? HistoryWindow.nothing;

  /// Copies messages with nothing missing between them, and says whether one of
  /// them was new to the memory.
  Future<bool> _copy(
    ChatKey chat,
    List<SavedMessage> messages, {
    int? fromMs,
    int? toMs,
  }) async {
    final changes = await _memory.write.apply([
      ChatWrites(
        chat,
        messages: [for (final row in messages) row.message],
        ids: [for (final row in messages) row.id],
        page: (
          covered: (
            fromMs: fromMs ?? messages.first.place.timeMs,
            toMs: toMs ?? messages.last.place.timeMs,
          ),
          isEmpty: false,
        ),
      ),
    ], applyEdit: _applyEdit);
    return changes.any((change) => change.added.isNotEmpty);
  }

  ChatMessage _applyEdit(ChatMessage message, MessageEdit edit) =>
      ObbyClient.edited(message, edit, casemapping: _casemapping());
}
