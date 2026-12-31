import 'package:meta/meta.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';

export 'package:obby_mobile/data/db/history_database.dart'
    show ChatSummary, PendingSend;

/// A network as one of its accounts sees it. Two logins never share history.
/// The login is empty for a guest, and the bouncer network is the bouncer's own
/// id of it, or empty without a bouncer.
typedef NetworkKey = ({String address, String login, String bouncerNetwork});

/// The target is the engine's folded name of a channel or a person.
typedef ChatKey = ({NetworkKey network, CaseFolded target});

/// Where a message sits in its chat, which a scroll position can hold. Messages
/// are in order of time, then of id.
typedef MessagePlace = ({int timeMs, int id});

/// By what a message that waits for the reader is marked.
typedef MarkingRules = ({List<String> ignored, List<String> words});

/// Whether a message is of somebody we ignore, and whether it is about us.
typedef Mark = ({bool ignored, bool mentionsMe}) Function(
  ChatMessage message, {
  required bool repliesToMe,
});

/// The next chat to mark, and after what in it.
typedef MarkingPlace = ({int chat, MessagePlace? after});

@immutable
final class SavedMessage {
  const new({required this.id, required this.message});

  /// A message that this version cannot read shows as an empty one, so the rest
  /// of its chat stays readable.
  new fromRow({
    required this.id,
    required int timeMs,
    required ChatMessage? message,
  }) : message =
           message ??
           ChatMessage(
             key: MessageKey(timeMs: timeMs, seq: 0),
             sender: '',
             kind: const MessageKindNotice(),
             text: '',
             mentionsMe: false,
             ignored: false,
             tags: const {},
             historical: true,
             own: false,
             pushed: false,
             reactions: const {},
           );

  /// Never used again after the message is gone.
  final int id;
  final ChatMessage message;

  MessagePlace get place => (timeMs: message.key.timeMs, id: id);
}

/// What happened in one chat since the last write.
@immutable
final class ChatWrites {
  const new(
    this.chat, {
    this.isKept = true,
    this.messages = const [],
    this.replacements = const [],
    this.ids = const [],
    this.edits = const [],
    this.page,
    this.gap,
    this.confirmed = const [],
    this.readMs,
  });

  final ChatKey chat;

  /// Without this, the messages only say where some are missing. Of the rest we
  /// keep what was deleted, confirmed and read.
  final bool isKept;

  /// In the order they arrived.
  final List<ChatMessage> messages;

  /// The server's own copies of messages that a push brought.
  final List<Replacement> replacements;

  /// The ids of [messages] in the history they are copied from, or empty.
  final List<int> ids;
  final List<ModelChangeMessageEdited> edits;

  /// Set when [messages] are the server's answer to a request for history.
  final ServerPage? page;

  /// A stretch the engine knows it has missed. It has to come once, and not
  /// after the first live message behind it, since we cannot see the hole by
  /// ourselves.
  final TimeSpan? gap;

  /// The ids of our messages that the server confirmed.
  final List<int> confirmed;

  /// The read position. It never moves back.
  final int? readMs;
}

/// A message, and the key of the one whose place it takes.
typedef Replacement = ({MessageKey key, ChatMessage message});

/// The stretch a request for history covered. A page of older messages covers
/// everything from its oldest message up to where the request started. It is
/// empty when the server had nothing, as opposed to nothing we show. Both ends
/// belong to the stretch.
typedef ServerPage = ({TimeSpan covered, bool isEmpty});

/// What a write changed, for whoever shows the chat. An edited message can have
/// another time than before.
typedef ChatChanges = ({
  ChatKey chat,
  List<SavedMessage> added,
  List<SavedMessage> edited,
});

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

  /// Stretches next to these messages that nobody has any more.
  final List<HistoryGap> lost;
}

/// The messages of one day of the reader's calendar.
typedef DayCount = ({DateTime day, int messages, int firstMs, int lastMs});
