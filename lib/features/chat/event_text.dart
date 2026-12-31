import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';

/// What happened, in a sentence, or null for a message that somebody wrote.
String? eventTextOf(ChatLine line, L10n l10n, MessageParser parser) {
  final message = line.message;
  final nick = _isolated(shownName(message.sender));
  final text = _isolated(parser.parse(message.text).oneLine);
  String withReason(String event) =>
      message.text.isEmpty ? event : '$event ($text)';
  return switch (message.kind) {
    MessageKindPrivmsg() || MessageKindNotice() => null,
    MessageKindCtcp(command: 'ACTION') => null,
    MessageKindCtcp(:final command) => l10n.chatEventCtcp(
      _isolated(shownName(command)),
      nick,
    ),
    MessageKindJoin() when _peopleIn(line) > 1 => l10n.chatEventCameBack(
      _peopleIn(line),
    ),
    MessageKindJoin() => switch (_goneIn(line)) {
      0 => l10n.chatEventJoined(nick),
      final times => l10n.chatEventReconnected(times, nick),
    },
    MessageKindPart() when _cameIn(line) => l10n.chatEventJoinedAndLeft(nick),
    MessageKindQuit() when _peopleIn(line) > 1 => withReason(
      l10n.chatEventSplit(_peopleIn(line)),
    ),
    MessageKindQuit() when _cameIn(line) => l10n.chatEventJoinedAndLeft(nick),
    MessageKindPart() => withReason(l10n.chatEventLeft(nick)),
    MessageKindQuit() => withReason(l10n.chatEventQuit(nick)),
    MessageKindKick(:final target) => withReason(
      l10n.chatEventKicked(nick, _isolated(shownName(target))),
    ),
    MessageKindNick(:final newNick) => l10n.chatEventRenamed(
      _isolated(shownName(newNick)),
      nick,
    ),
    MessageKindTopic() =>
      message.text.isEmpty
          ? l10n.chatEventTopicRemoved(nick)
          : l10n.chatEventTopic(nick, text),
    MessageKindMode() => l10n.chatEventMode(
      _isolated(removeHidden(message.text)),
      nick,
    ),
  };
}

int _peopleIn(ChatLine line) =>
    line.saved.map((one) => one.message.sender).toSet().length;

int _goneIn(ChatLine line) =>
    line.saved.where((one) => one.message.kind is! MessageKindJoin).length;

bool _cameIn(ChatLine line) => _goneIn(line) < line.saved.length;

/// Keeps the direction of a name out of the sentence around it.
String _isolated(String text) => '\u2068$text\u2069';
