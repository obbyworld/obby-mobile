import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// The way back to the newest item, with the next mention above it.
class TimelineJumpButtons extends StatelessWidget {
  const new({
    required this.onLatest,
    this.unread = 0,
    this.mentions = 0,
    this.onNextMention,
    super.key,
  });

  final VoidCallback onLatest;
  final int unread;
  final int mentions;
  final VoidCallback? onNextMention;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final words = L10n.of(context);
    // A tap here leaves the keyboard open.
    return TextFieldTapRegion(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (mentions > 0 && onNextMention != null)
            _JumpButton(
              icon: Icons.alternate_email,
              label: words.timelineNextMention,
              count: mentions,
              color: colors.mention,
              onPressed: onNextMention!,
            ),
          _JumpButton(
            icon: Icons.arrow_downward,
            label: words.timelineScrollToBottom,
            count: unread,
            color: colors.accent,
            onPressed: onLatest,
          ),
        ],
      ),
    );
  }
}

class _JumpButton extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    required this.onPressed,
  });

  static const _largestCount = 99;

  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Badge.count(
      count: count,
      maxCount: _largestCount,
      isLabelVisible: count > 0,
      backgroundColor: color,
      textColor: colors.onAccent,
      child: IconButton(
        onPressed: onPressed,
        tooltip: label,
        icon: Icon(icon),
        style: IconButton.styleFrom(
          backgroundColor: colors.raised,
          foregroundColor: colors.text,
          minimumSize: const Size.square(kMinInteractiveDimension),
        ),
      ),
    );
  }
}
