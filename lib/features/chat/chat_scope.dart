import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/piece_spans.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';

/// Shows [message] with what it links to. [text] shows what it says, and
/// [preview] is what the server found at its first link.
typedef MediaBuilder = Widget Function(
  BuildContext context,
  ChatMessage message,
  ParsedMessage parsed,
  ChatScope scope, {
  required Widget Function(ParsedMessage said) text,
  Widget? preview,
});

/// What the menu of [message] offers for a file in it.
typedef FileActions = List<RowAction> Function(
  BuildContext context,
  ChatMessage message,
  ParsedMessage parsed,
);

/// Draws the first picture of [message], or returns null when it has none that
/// may load.
typedef ThumbnailBuilder = Widget? Function(
  ChatMessage message,
  ParsedMessage parsed,
);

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
    required this.targetOf,
    required this.keys,
    required this.parser,
    required this.avatars,
    required this.onReplyTo,
    required this.onPerson,
    required this.onIrcLink,
    required this.messages,
    required this.ignores,
    required this.hostsOf,
    this.previewImages,
    this.emoji,
    this.media,
    this.loaderOf,
    this.fileActions,
    this.thumbnail,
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
  final void Function(PendingSend send, {required bool mayBePlain}) sendAgain;
  final ValueChanged<PendingSend> forgetSend;

  /// Starts a reply to a message.
  final ValueChanged<ChatMessage> onReply;
  final ValueNotifier<List<String>> recentEmoji;
  final ValueNotifier<int> emojiTone;
  final CaseFolded Function(String nick) fold;
  final ValueListenable<Person?> Function(String nick) personOf;
  final ValueListenable<TargetSummary?> Function(String name) targetOf;

  /// Whether private messages can be sent at all.
  final ValueListenable<KeysStatus> keys;
  final MessageParser parser;

  /// Whose reactions nobody wants to see.
  final bool Function(String nick) ignores;

  /// Tells when [ignores] may answer differently for one of these nicks.
  final Listenable Function(Iterable<String> nicks) hostsOf;
  final AvatarBuilder avatars;

  /// Goes to the message with this msgid.
  final ValueChanged<String> onReplyTo;

  /// Shows what can be done with the person who has this nick.
  final ValueChanged<String> onPerson;
  final ValueChanged<ServerLink> onIrcLink;

  /// Draws the image of a link preview, or returns null when it may not load.
  final PictureBuilder? previewImages;
  final PictureBuilder? emoji;
  final MediaBuilder? media;

  /// Shows what is at an address in the chat from now on, or null when there is
  /// nothing more to show.
  final VoidCallback? Function(String address)? loaderOf;
  final FileActions? fileActions;
  final ThumbnailBuilder? thumbnail;

  /// The messages we have in memory, oldest first.
  final ValueListenable<List<ChatMessage>> messages;
  final VoidCallback? Function(String channel)? channelAction;
  final bool marksMentions;

  /// Whether a swipe replies, and leaves the members to their button.
  final bool swipesToReply;
}
