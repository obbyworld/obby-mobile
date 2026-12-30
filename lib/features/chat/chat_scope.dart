import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/piece_spans.dart';

/// What every row of a chat needs beside its message. A new one builds all rows
/// again, so it changes only with the chat, our nick or a setting.
@immutable
final class ChatScope {
  const new({
    required this.target,
    required this.me,
    required this.can,
    required this.send,
    required this.sendAgain,
    required this.forgetSend,
    required this.onReply,
    required this.recentEmoji,
    required this.emojiTone,
    required this.fold,
    required this.personOf,
    required this.parser,
    required this.avatars,
    required this.onReplyTo,
    required this.onPerson,
    required this.onIrcLink,
    this.previewImages,
    this.emoji,
    this.pictures,
    this.channelAction,
    this.marksMentions = true,
    this.swipesToReply = false,
  });

  /// The channel or the person, as the server spells it.
  final String target;

  /// Our nick.
  final String me;

  /// What works with messages on this server.
  final Abilities can;
  final ValueChanged<Command> send;

  /// Sends a message that failed once more.
  final ValueChanged<PendingSend> sendAgain;
  final ValueChanged<PendingSend> forgetSend;

  /// Starts a reply to a message.
  final ValueChanged<ChatMessage> onReply;
  final ValueNotifier<List<String>> recentEmoji;
  final ValueNotifier<int> emojiTone;
  final CaseFolded Function(String nick) fold;
  final ValueListenable<Person?> Function(String nick) personOf;
  final MessageParser parser;
  final AvatarBuilder avatars;

  /// Goes to the message with this msgid.
  final ValueChanged<String> onReplyTo;

  /// Shows what can be done with the person who has this nick.
  final ValueChanged<String> onPerson;
  final ValueChanged<ServerLink> onIrcLink;

  /// Draws the image of a link preview, or returns null when it may not load.
  final PictureBuilder? previewImages;
  final PictureBuilder? emoji;
  final PictureBuilder? pictures;
  final VoidCallback? Function(String channel)? channelAction;
  final bool marksMentions;

  /// Whether a swipe replies, and leaves the members to their button.
  final bool swipesToReply;
}
