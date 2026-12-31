import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The message that another one replies to. A tap goes there.
class ReplyQuote extends StatelessWidget {
  const new(this.message, this.scope, {required this.onTap, super.key});

  /// Null when we have not loaded it.
  final ChatMessage? message;
  final ChatScope scope;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final message = this.message;
    final thumbnail = message == null
        ? null
        : scope.thumbnail?.call(message, scope.parser.parse(message.text));
    return Material(
      color: ObbyColors.of(context).pane,
      borderRadius: BorderRadius.circular(ObbyRadius.control),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              spacing: 10,
              children: [
                Icon(
                  Icons.reply_rounded,
                  size: 18,
                  color: text.bodySmall!.color,
                ),
                Expanded(
                  child: message == null
                      ? Text(l10n.chatGoToReply, style: text.bodySmall)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            OneLine(
                              shownName(message.sender),
                              style: text.labelMedium!.mono,
                            ),
                            OneLine(
                              quotedText(
                                message,
                                l10n,
                                scope,
                                hasPicture: thumbnail != null,
                              ),
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                ),
                if (thumbnail != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox.square(dimension: 36, child: thumbnail),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String quotedText(
  ChatMessage message,
  L10n l10n,
  ChatScope scope, {
  required bool hasPicture,
}) {
  if (message.redacted != null) return l10n.chatDeleted;
  final parsed = scope.parser.parse(message.text);
  final said = hasPicture ? parsed.withoutLastLinks((_) => true) : parsed;
  return switch (message.encryption) {
    MessageEncryptionUnreadable() => l10n.chatEncryptedMessage,
    MessageEncryptionFile(:final file) => shownName(file.name),
    null || MessageEncryptionEncrypted() || MessageEncryptionUnprotected() =>
      hasPicture && said.blocks.isEmpty ? l10n.mediaImage : said.oneLine,
  };
}
