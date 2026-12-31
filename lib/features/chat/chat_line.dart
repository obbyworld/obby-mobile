import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';

const _longestPause = Duration(minutes: 5);

sealed class ChatItem {
  const new();

  Object get id;
  DateTime get time;
}

/// A place where messages may be missing.
@immutable
final class ChatGap extends ChatItem {
  const new(this.below, {this.fillable});

  /// The first message after it.
  final SavedMessage below;

  /// What starts with [below], or null when nobody has the missing messages any
  /// more.
  final HistoryWindow? fillable;

  @override
  Object get id => ('gap', below.id);
  @override
  DateTime get time => timeOf(below.message);

  @override
  bool operator ==(Object other) =>
      other is ChatGap &&
      other.id == id &&
      (other.fillable == null) == (fillable == null);

  @override
  int get hashCode => id.hashCode;
}

/// One row of a chat: a message, or what one person did several times in a row.
@immutable
final class ChatLine extends ChatItem {
  const new(
    this.saved, {
    required this.startsGroup,
    this.repliedTo,
    this.send,
    this.isMarked = false,
  });

  static const markStays = Duration(seconds: 2);

  final List<SavedMessage> saved;

  /// Whether it says who wrote it and when.
  final bool startsGroup;

  /// Null when there is none, or when we have not loaded it.
  final ChatMessage? repliedTo;

  /// Set until the server confirms our message.
  final PendingSend? send;

  /// Whether the reader just jumped to it.
  final bool isMarked;

  /// The id of the newest message, since older ones join while they load.
  @override
  int get id => saved.last.id;
  ChatMessage get message => saved.last.message;
  @override
  DateTime get time => timeOf(message);

  @override
  bool operator ==(Object other) =>
      other is ChatLine &&
      other.id == id &&
      other.startsGroup == startsGroup &&
      other.repliedTo == repliedTo &&
      other.send == send &&
      other.isMarked == isMarked &&
      other.saved.length == saved.length &&
      saved.indexed.every((at) => at.$2.message == other.saved[at.$1].message);

  @override
  int get hashCode => id;
}

DateTime timeOf(ChatMessage message) =>
    DateTime.fromMillisecondsSinceEpoch(message.key.timeMs);

/// The rows of a chat, oldest first. Messages that [hides] accepts are left
/// out.
List<ChatItem> itemsOf(
  List<HistoryWindow> windows, {
  required CaseFolded Function(String nick) fold,
  required bool Function(ChatMessage message) hides,
  List<PendingSend> sends = const [],
  ChatMessage Function(PendingSend send)? messageOf,
  int? marked,
}) {
  final byMsgid = {
    for (final window in windows)
      for (final SavedMessage(:message) in window.messages)
        if (!hides(message)) ?message.msgid: message,
  };
  final items = <ChatItem>[];
  void add(SavedMessage one, {PendingSend? send}) {
    final message = one.message;
    if (hides(message)) return;
    final above = switch (items.lastOrNull) {
      final ChatLine line => line,
      ChatGap() || null => null,
    };
    if (above != null && _joinsRow(above.message, message, fold)) {
      above.saved.add(one);
      return;
    }
    items.add(
      ChatLine(
        [one],
        startsGroup: above == null || !_continues(above.message, message, fold),
        repliedTo: byMsgid[message.replyTo],
        send: send,
        isMarked: one.id == marked,
      ),
    );
  }

  for (final window in windows) {
    final lost = [for (final gap in window.lost) gap.beforeMs]..sort();
    var passed = 0;
    for (final (index, one) in window.messages.indexed) {
      final before = passed;
      while (passed < lost.length && lost[passed] <= one.message.key.timeMs) {
        passed++;
      }
      if (index > 0 && passed > before) items.add(ChatGap(one));
      if (index == 0 && window != windows.first) {
        items.add(ChatGap(one, fillable: window));
      }
      add(one);
    }
  }
  for (final send in sends) {
    add(
      SavedMessage(id: send.id, message: messageOf!(send)),
      send: send,
    );
  }
  return items;
}

bool _joinsRow(
  ChatMessage above,
  ChatMessage message,
  CaseFolded Function(String nick) fold,
) => _isSameVisit(above, message, fold) || _isSameSplit(above, message);

/// Servers that lose or find each other move many people at once.
bool _isSameSplit(ChatMessage above, ChatMessage message) =>
    switch ((above.kind, message.kind)) {
      (MessageKindQuit(netsplit: true), MessageKindQuit(netsplit: true)) =>
        above.text == message.text,
      (MessageKindJoin(netjoin: true), MessageKindJoin(netjoin: true)) => true,
      _ => false,
    };

/// Coming and going in the past is one line. What happens now stays apart, so
/// a row the reader has seen does not change.
bool _isSameVisit(
  ChatMessage above,
  ChatMessage message,
  CaseFolded Function(String nick) fold,
) =>
    above.historical &&
    message.historical &&
    _isVisit(above.kind) &&
    _isVisit(message.kind) &&
    _isSameDay(above, message) &&
    fold(above.sender) == fold(message.sender);

bool _isVisit(MessageKind kind) =>
    kind is MessageKindJoin ||
    kind is MessageKindPart ||
    kind is MessageKindQuit;

bool _isSaid(MessageKind kind) =>
    kind is MessageKindPrivmsg || kind is MessageKindNotice;

bool _continues(
  ChatMessage above,
  ChatMessage message,
  CaseFolded Function(String nick) fold,
) =>
    _isSaid(above.kind) &&
    _isSaid(message.kind) &&
    (above.kind is MessageKindNotice) == (message.kind is MessageKindNotice) &&
    above.recipient == null &&
    message.recipient == null &&
    message.context == null &&
    above.context == null &&
    above.account == message.account &&
    (above.encryption is MessageEncryptionUnprotected) ==
        (message.encryption is MessageEncryptionUnprotected) &&
    timeOf(message).difference(timeOf(above)) <= _longestPause &&
    _isSameDay(above, message) &&
    fold(above.sender) == fold(message.sender);

bool _isSameDay(ChatMessage a, ChatMessage b) =>
    DateUtils.isSameDay(timeOf(a), timeOf(b));
