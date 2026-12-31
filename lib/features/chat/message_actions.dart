import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/message_author.dart';
import 'package:obby_mobile/features/chat/message_reader.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_picker.dart';
import 'package:obby_mobile/ui/emoji/emoji_search.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const _usualReactions = ['👍', '❤️', '😂', '🎉', '😮', '😢'];

/// What we can do with a message.
extension MessageRights on ChatScope {
  bool canReply(ChatMessage message) =>
      message.msgid != null && message.redacted == null && can.reply;

  /// A reaction goes to the whole chat, so it would tell everybody of a message
  /// that only some can see.
  bool canReact(ChatMessage message) =>
      message.msgid != null &&
      message.redacted == null &&
      message.recipient == null &&
      can.react;

  bool canDelete(ChatMessage message) =>
      (message.own ||
          (targetOf(target).value?.mayDeleteOthers ?? .no) != .no) &&
      message.msgid != null &&
      message.redacted == null &&
      message.recipient == null &&
      can.delete;

  Set<String> reactionsOfMine(ChatMessage message) => {
    for (final MapEntry(key: emoji, value: nicks) in message.reactions.entries)
      if (nicks.any((nick) => fold(nick) == fold(me))) emoji,
  };

  /// Adds our reaction, or takes it back.
  void toggleReaction(ChatMessage message, String emoji) {
    final known = message.reactions.keys.firstWhere(
      (other) => _plain(other) == _plain(emoji),
      orElse: () => emoji,
    );
    final isMine = reactionsOfMine(message).contains(known);
    if (isMine && !can.unreact) return;
    send(
      isMine
          ? CommandRemoveReaction(
              target: target,
              msgid: message.msgid!,
              emoji: known,
            )
          : CommandAddReaction(
              target: target,
              msgid: message.msgid!,
              emoji: known,
            ),
    );
  }
}

/// Some clients leave out the mark that asks for the colourful form.
String _plain(String emoji) => emoji.replaceAll('\u{fe0f}', '');

Future<void> pickReaction(
  BuildContext context,
  ChatMessage message,
  ChatScope scope,
) async {
  final emoji = await pickEmoji(
    context,
    recent: scope.recentEmoji,
    tone: scope.emojiTone,
    chosen: scope.reactionsOfMine(message),
  );
  if (emoji != null) scope.toggleReaction(message, emoji);
}

/// Opens everything that can be done with [message].
Future<void> showMessageSheet(
  BuildContext row,
  ChatMessage message,
  ChatScope scope,
) {
  // The row may scroll away or change while the sheet is open.
  final context = Navigator.of(row).context;
  final l10n = L10n.of(context);
  return showRowSheet(
    context,
    title: shownName(message.sender),
    subtitle: fullTimeText(context, timeOf(message)),
    header: scope.canReact(message) ? _QuickReactions(message, scope) : null,
    actions: [
      if (scope.canReply(message))
        RowAction(
          label: l10n.chatReply,
          icon: Icons.reply_rounded,
          onPressed: () => scope.onReply(message),
        ),
      if (_hasText(message))
        RowAction(
          label: l10n.messageCopy,
          icon: Icons.copy_rounded,
          onPressed: () => copyMessage(context, message),
        ),
      if (_hasText(message))
        RowAction(
          label: l10n.chatSelectText,
          icon: Icons.text_fields_rounded,
          onPressed: () => showMessageReader(context, message, scope),
        ),
      if (_hasText(message))
        if (scope.parser.parse(message.text).firstLink case final link?)
          RowAction(
            label: l10n.chatCopyLink,
            icon: Icons.link_rounded,
            onPressed: () => unawaited(_copy(context, link)),
          ),
      ...?scope.fileActions?.call(
        context,
        message,
        scope.parser.parse(message.text),
      ),
      RowAction(
        label: l10n.chatViewProfile,
        icon: Icons.person_outline_rounded,
        onPressed: () => scope.onPerson(message.sender),
      ),
      if (scope.canDelete(message))
        RowAction(
          label: l10n.chatDelete,
          icon: Icons.delete_outline_rounded,
          isDanger: true,
          onPressed: () => unawaited(_delete(context, message, scope)),
        ),
    ],
  );
}

bool _hasText(ChatMessage message) =>
    message.redacted == null &&
    switch (message.encryption) {
      MessageEncryptionUnreadable() => false,
      null ||
      MessageEncryptionFile() ||
      MessageEncryptionEncrypted() ||
      MessageEncryptionUnprotected() => message.text.isNotEmpty,
    };

/// Copies the whole message as it was typed, without colours and hidden
/// controls.
void copyMessage(BuildContext context, ChatMessage message) {
  final ChatMessage(:text) = message;
  final raw = RawText(
    text,
    mostCharacters: text.length,
    mostLines: text.length,
  );
  unawaited(_copy(context, raw.text));
}

Future<void> _copy(BuildContext context, String text) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = L10n.of(context).messageCopied;
  await Clipboard.setData(ClipboardData(text: text));
  if (await confirmsCopies() || !messenger.mounted) return;
  messenger.showSnackBar(
    SnackBar(content: Text(done), duration: const Duration(seconds: 2)),
  );
}

Future<void> _delete(
  BuildContext context,
  ChatMessage message,
  ChatScope scope,
) async {
  final l10n = L10n.of(context);
  final isSure = await confirmDestructive(
    context,
    title: l10n.chatDeleteTitle,
    message: l10n.chatDeleteQuestion,
    action: l10n.chatDelete,
  );
  if (!isSure) return;
  scope.send(CommandRedactMessage(target: scope.target, msgid: message.msgid!));
}

class _QuickReactions extends StatelessWidget {
  const new(this.message, this.scope);

  final ChatMessage message;
  final ChatScope scope;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final mine = scope.reactionsOfMine(message).map(_plain).toSet();
    final offered = <String, String>{
      for (final emoji in scope.recentEmoji.value.followedBy(_usualReactions))
        _plain(emoji): emoji,
    }.values;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final emoji in offered.take(
              math.min(
                _usualReactions.length,
                constraints.maxWidth ~/ kMinInteractiveDimension - 1,
              ),
            ))
              IconButton(
                tooltip: mine.contains(_plain(emoji))
                    ? l10n.chatRemoveReaction(emoji)
                    : l10n.chatAddReactionOf(emoji),
                isSelected: mine.contains(_plain(emoji)),
                style: IconButton.styleFrom(
                  backgroundColor: mine.contains(_plain(emoji))
                      ? ObbyColors.of(context).accent.withValues(alpha: 0.3)
                      : null,
                ),
                onPressed: () {
                  Navigator.pop(context);
                  rememberEmoji(scope.recentEmoji, emoji);
                  scope.toggleReaction(message, emoji);
                },
                icon: Text(
                  emoji,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(fontSize: 24, height: 1),
                ),
              ),
            IconButton(
              tooltip: l10n.chatPickEmoji,
              onPressed: () {
                final chat = Navigator.of(context)..pop();
                unawaited(pickReaction(chat.context, message, scope));
              },
              icon: const Icon(Icons.add_reaction_outlined),
            ),
          ],
        ),
      ),
    );
  }
}
