import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// A note above a list or a chat, with the action that helps. A question has an
/// [other] one.
class ActionStrip extends StatelessWidget {
  const new(
    this.text, {
    this.action,
    this.onAction,
    this.other,
    this.onOther,
    this.onDismiss,
    super.key,
  });

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final String? other;
  final VoidCallback? onOther;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Material(
        color: colors.raised,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        12,
                        12,
                        onDismiss == null ? 12 : 0,
                        action == null ? 12 : 0,
                      ),
                      child: Text(
                        text,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                  if (action != null)
                    Wrap(
                      runSpacing: 8,
                      children: [
                        for (final (label, onPressed) in [
                          (action, onAction),
                          (other, onOther),
                        ])
                          if (label != null)
                            TextButton(
                              // It ends a press when the button changes under
                              // the finger.
                              key: ValueKey(label),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              onPressed: onPressed,
                              child: Text(label),
                            ),
                      ],
                    ),
                ],
              ),
            ),
            if (onDismiss != null)
              IconButton(
                tooltip: L10n.of(context).close,
                icon: const Icon(Icons.close_rounded, size: 20),
                color: colors.muted,
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}
