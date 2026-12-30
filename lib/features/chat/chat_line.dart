import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';

const _longestPause = Duration(minutes: 5);

/// One row of a chat: a message, or what one person did several times in a row.
@immutable
final class ChatLine {
  const new(this.saved, {required this.startsGroup, this.repliedTo});

  final List<SavedMessage> saved;

  /// Whether it says who wrote it and when.
  final bool startsGroup;

  /// Null when there is none, or when we have not loaded it.
  final ChatMessage? repliedTo;

  /// The id of the newest message, since older ones join while they load.
  int get id => saved.last.id;
  ChatMessage get message => saved.last.message;
  DateTime get time => timeOf(message);

  @override
  bool operator ==(Object other) =>
      other is ChatLine &&
      other.id == id &&
      other.startsGroup == startsGroup &&
      other.repliedTo == repliedTo &&
      other.saved.length == saved.length &&
      saved.indexed.every((at) => at.$2.message == other.saved[at.$1].message);

  @override
  int get hashCode => id;
}

DateTime timeOf(ChatMessage message) =>
    DateTime.fromMillisecondsSinceEpoch(message.key.timeMs);

/// The rows for [saved], oldest first. Kinds that [shows] refuses are left out.
List<ChatLine> linesOf(
  List<SavedMessage> saved, {
  required CaseFolded Function(String nick) fold,
  required bool Function(MessageKind kind) shows,
}) {
  final byMsgid = {
    for (final SavedMessage(:message) in saved) ?message.msgid: message,
  };
  final lines = <ChatLine>[];
  for (final one in saved) {
    final message = one.message;
    if (!shows(message.kind)) continue;
    final above = lines.lastOrNull;
    if (above != null && _joinsRow(above.message, message, fold)) {
      above.saved.add(one);
      continue;
    }
    lines.add(
      ChatLine(
        [one],
        startsGroup: above == null || !_continues(above.message, message, fold),
        repliedTo: byMsgid[message.replyTo],
      ),
    );
  }
  return lines;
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
