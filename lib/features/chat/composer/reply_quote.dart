import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The message being replied to, above the text of the reply.
class ReplyQuote extends StatelessWidget {
  const new(this.message, {required this.onCancel, super.key});

  final ChatMessage message;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final said = RawText(message.text, mostCharacters: 160, mostLines: 1).text;
    return Row(
      children: [
        const SizedBox(width: 16),
        Icon(Icons.reply_rounded, size: 18, color: colors.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: shownName(message.sender),
                  style: text.labelLarge!.mono,
                ),
                TextSpan(text: '  ${removeHidden(said).trim()}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall,
          ),
        ),
        IconButton(
          tooltip: L10n.of(context).composerCancelReply,
          color: colors.muted,
          icon: const Icon(Icons.close_rounded),
          onPressed: onCancel,
        ),
      ],
    );
  }
}
