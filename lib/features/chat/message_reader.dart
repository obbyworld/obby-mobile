import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/message_actions.dart';
import 'package:obby_mobile/features/chat/message_author.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';

/// Opens the whole of a message, where its text can be selected.
Future<void> showMessageReader(
  BuildContext row,
  ChatMessage message,
  ChatScope scope,
) {
  // The row may scroll away or change while the reader is open.
  final chat = Navigator.of(row).context;
  final text = scope.parser.parseWhole(message.text);
  final l10n = L10n.of(chat);
  return showObbyListSheet(
    chat,
    title: shownName(message.sender),
    builder: (context, scroll) {
      void leaveFor(VoidCallback action) {
        Navigator.pop(context);
        action();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text(
                  fullTimeText(context, timeOf(message)),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                SelectionArea(
                  child: MessageText(
                    text,
                    onLink: (address, shownText) => openChatLink(
                      context,
                      scope.onIrcLink,
                      address,
                      shownText,
                    ),
                    channelAction: (channel) =>
                        switch (scope.channelAction?.call(channel)) {
                          null => null,
                          final open => () => leaveFor(open),
                        },
                    emoji: scope.emoji,
                    pictures: scope.pictures,
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(
                children: [
                  if (scope.canReply(message))
                    TextButton.icon(
                      onPressed: () => leaveFor(() => scope.onReply(message)),
                      icon: const Icon(Icons.reply_rounded),
                      label: Text(l10n.chatReply),
                    ),
                  TextButton.icon(
                    onPressed: () => leaveFor(() => copyMessage(chat, message)),
                    icon: const Icon(Icons.copy_rounded),
                    label: Text(l10n.messageCopy),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
