import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/outbox.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The messages whose files are on their way to [chat], one row for each.
class OutgoingStrip extends StatelessWidget {
  const new(this.outbox, this.chat, {super.key});

  final Outbox outbox;
  final String chat;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: outbox,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final message in outbox.to(chat))
          _OutgoingRow(message, () => outbox.cancel(message)),
      ],
    ),
  );
}

class _OutgoingRow extends StatelessWidget {
  const new(this.message, this.onCancel);

  final Outgoing message;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final texts = L10n.of(context);
    final colors = ObbyColors.of(context);
    final uploading = texts.fileUploading(message.names.length);
    final label = switch (message.names) {
      [final name] => shownName(name),
      _ => uploading,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Material(
        color: colors.raised,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 48,
              child: Center(
                child: SizedBox.square(
                  dimension: 24,
                  child: ValueListenableBuilder(
                    valueListenable: message.progress,
                    builder: (context, progress, _) =>
                        CircularProgressIndicator(
                          value: progress,
                          semanticsLabel: uploading,
                          strokeWidth: 3,
                          backgroundColor: colors.chat,
                        ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  label,
                  textDirection: directionOfText(label),
                  textAlign: sideOf(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
            IconButton(
              tooltip: '${texts.fileCancelUpload}\n$label',
              icon: const Icon(Icons.close_rounded, size: 20),
              color: colors.muted,
              onPressed: onCancel,
            ),
          ],
        ),
      ),
    );
  }
}
