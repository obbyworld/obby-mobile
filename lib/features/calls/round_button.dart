import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

class RoundButton extends StatelessWidget {
  const new({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isOn,
    this.isWaiting = false,
    this.color,
    super.key,
  });

  static const _size = 56.0;

  final String label;
  final IconData icon;

  /// Null for what is not turned on and off.
  final bool? isOn;
  final bool isWaiting;
  final Color? color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final isFilled = color != null || (isOn ?? false);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: kMinInteractiveDimension,
        minHeight: kMinInteractiveDimension,
        maxWidth: _size,
        maxHeight: _size,
      ),
      child: AspectRatio(
        aspectRatio: 1,
        child: MergeSemantics(
          child: Semantics(
            toggled: isOn,
            child: IconButton.filled(
              tooltip: label,
              style: IconButton.styleFrom(
                backgroundColor:
                    color ?? (isFilled ? colors.accent : colors.raised),
                foregroundColor: isFilled
                    ? colors.onAccent
                    : isWaiting
                    ? colors.muted
                    : colors.text,
              ),
              iconSize: 26,
              onPressed: onPressed,
              icon: Icon(icon),
            ),
          ),
        ),
      ),
    );
  }
}
