import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/channels/list_marks.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/drop_slot.dart';
import 'package:obby_mobile/ui/reorder/reorder_list.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The space the list leaves beside its rows.
const rowMargin = 8.0;

/// How far the channels of a folder are set in from its edge.
const folderIndent = 20.0;

/// The shape every row of the list shares: a surface that shows only when the
/// row is selected, lifted or taking a drop.
class ListRow extends StatelessWidget {
  const new({
    required this.leading,
    required this.child,
    required this.phase,
    required this.semanticsLabel,
    this.trailing = const [],
    this.isSelected = false,
    this.isInFolder = false,
    this.onTap,
    super.key,
  });

  final Widget leading;
  final Widget child;
  final List<Widget> trailing;
  final RowPhase phase;
  final bool isSelected;
  final bool isInFolder;
  final VoidCallback? onTap;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final surface = switch (phase) {
      RowPhase.lifted => colors.raised,
      RowPhase.receiving => Color.alphaBlend(
        colors.accent.withValues(alpha: 0.3),
        colors.pane,
      ),
      RowPhase.resting => isSelected ? colors.raised : Colors.transparent,
    };
    final row = Padding(
      padding: EdgeInsetsDirectional.only(start: isInFolder ? folderIndent : 0),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        clipBehavior: Clip.hardEdge,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
            child: Row(
              children: [
                if (showsPictures(context)) ...[
                  ExcludeSemantics(child: leading),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Semantics(
                    label: semanticsLabel,
                    selected: isSelected,
                    button: true,
                    excludeSemantics: true,
                    child: child,
                  ),
                ),
                for (final widget in trailing) ...[
                  const SizedBox(width: 8),
                  widget,
                ],
                if (trailing.isNotEmpty) const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
    if (!isInFolder || phase == RowPhase.lifted) return row;
    return CustomPaint(
      painter: _GuidePainter(
        color: Theme.of(context).dividerTheme.color!,
        direction: Directionality.of(context),
      ),
      child: row,
    );
  }
}

class _GuidePainter extends CustomPainter {
  const new({required this.color, required this.direction});

  final Color color;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) => paintGroupGuide(
    canvas,
    size,
    indent: folderIndent,
    color: color,
    direction: direction,
  );

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.color != color || old.direction != direction;
}

/// The label a screen reader speaks for a row with unread messages.
String spokenLabel(
  L10n l10n,
  List<String> parts, {
  int unread = 0,
  int mentions = 0,
  bool isMuted = false,
}) => [
  ...parts.where((part) => part.isNotEmpty),
  if (mentions > 0)
    l10n.unreadMentions(mentions)
  else if (unread > 0)
    l10n.unreadMessages,
  if (isMuted) l10n.channelsMuted,
].join(', ');

/// The visible way to a row's actions, on the row that is open.
class RowOptionsButton extends StatelessWidget {
  const new({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: L10n.of(context).reorderMoreActions,
    icon: const Icon(Icons.more_horiz_rounded),
    color: ObbyColors.of(context).muted,
    onPressed: onPressed,
  );
}
