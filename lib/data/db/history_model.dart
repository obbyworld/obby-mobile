import 'package:meta/meta.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';

/// A network as one of its accounts sees it. Two logins never share history.
/// The login is empty for a guest, and the bouncer network is the bouncer's own
/// id of it, or empty without a bouncer.
typedef NetworkKey = ({String address, String login, String bouncerNetwork});

/// The target is the engine's folded name of a channel or a person.
typedef ChatKey = ({NetworkKey network, CaseFolded target});

/// Where a message sits in its chat. Messages are in order of time, then of id.
typedef MessagePlace = ({int timeMs, int id});

@immutable
final class SavedMessage {
  const new({required this.id, required this.message});

  /// Never used again after the message is gone, so it can name a scroll
  /// position.
  final int id;
  final ChatMessage message;

  MessagePlace get place => (timeMs: message.key.timeMs, id: id);
}

/// Whether a chat may be written to the disk. Whoever writes has to say so for
/// each chat, each time.
enum Keeping {
  saved,

  /// The reader turned saving off. What is there stays.
  historyOff,
  encrypted,

  /// Services get passwords by message.
  service,
}

/// What happened in one chat since the last write.
@immutable
final class ChatWrites {
  const new(
    this.chat,
    this.keeping, {
    this.messages = const [],
    this.edits = const [],
    this.page,
    this.gap,
    this.confirmed = const [],
  });

  final ChatKey chat;
  final Keeping keeping;

  /// In the order they arrived.
  final List<ChatMessage> messages;
  final List<ModelChangeMessageEdited> edits;

  /// Set when [messages] are the server's answer to a request for history.
  final ServerPage? page;

  /// A stretch the engine knows it has missed. It has to come once, and not
  /// after the first live message behind it, since we cannot see the hole by
  /// ourselves.
  final TimeSpan? gap;

  /// Our messages that the server confirmed, by the id `addSend` gave them.
  final List<int> confirmed;
}

/// The stretch a request for history covered. A page of older messages covers
/// everything from its oldest message up to where the request started.
@immutable
final class ServerPage {
  const new(this.covered, {required this.isEmpty});

  final TimeSpan covered;

  /// The server had nothing, as opposed to nothing we show.
  final bool isEmpty;
}

/// What a write changed, for whoever shows the chat.
@immutable
final class ChatChanges {
  const new(this.chat, {required this.added, required this.edited});

  final ChatKey chat;
  final List<SavedMessage> added;
  final List<SavedMessage> edited;
}

/// Where to open a chat.
sealed class HistoryAnchor {
  const new();
}

final class NewestAnchor extends HistoryAnchor {
  const new();
}

final class MessageAnchor extends HistoryAnchor {
  const new(this.id);

  final int id;
}

final class MsgidAnchor extends HistoryAnchor {
  const new(this.msgid);

  final String msgid;
}

/// The first message at this time or later.
final class TimeAnchor extends HistoryAnchor {
  const new(this.timeMs);

  final int timeMs;
}

/// The first message from someone else after the read position, or the newest
/// message when all are read.
final class UnreadAnchor extends HistoryAnchor {
  const new();
}

/// What lies past the first or last message of a window.
sealed class HistoryEdge {
  const new();
}

final class MoreSaved extends HistoryEdge {
  const new();
}

/// Ask the server for these before reading on.
final class MissingHere extends HistoryEdge {
  const new(this.gap);

  final HistoryGap gap;
}

final class NothingSaved extends HistoryEdge {
  const new();
}

/// Messages without a gap between them, oldest first.
@immutable
final class HistoryWindow {
  const new({
    required this.messages,
    required this.older,
    required this.newer,
    this.anchor,
    this.lost = const [],
  });

  static const nothing = HistoryWindow(
    messages: [],
    older: NothingSaved(),
    newer: NothingSaved(),
  );

  final List<SavedMessage> messages;
  final HistoryEdge older;
  final HistoryEdge newer;

  /// The message the window was opened at.
  final SavedMessage? anchor;

  /// Stretches next to these messages that nobody has any more.
  final List<HistoryGap> lost;
}

/// The read position of a chat and what came after it.
@immutable
final class ChatSummary {
  const new({
    required this.target,
    required this.readMs,
    required this.newestMs,
    required this.unread,
    required this.mentions,
  });

  final CaseFolded target;

  /// Null until the server has told us its marker, and 0 when nothing was read
  /// yet.
  final int? readMs;
  final int? newestMs;

  /// Messages from others, and 0 as long as [readMs] is null.
  final int unread;

  /// Those of [unread] that name us or reply to us.
  final int mentions;
}

/// One of our own messages the server has not confirmed yet.
@immutable
final class PendingSend {
  const new({
    required this.id,
    required this.timeMs,
    required this.command,
    this.failure,
  });

  /// Not used again after a restart, so it can be the engine's send id.
  final int id;
  final int timeMs;
  final Command command;

  /// A code for the reason, or null while the message is on its way.
  final String? failure;
}

@immutable
final class SearchHit {
  const new(this.chat, this.message);

  final ChatKey chat;
  final SavedMessage message;
}

@immutable
final class SearchPage {
  const new(this.hits, {this.next});

  /// Newest first.
  final List<SearchHit> hits;

  /// Where the next page starts, or null after the last one.
  final MessagePlace? next;
}

typedef DayCount = ({DateTime day, int messages});
