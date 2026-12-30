import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// A count for mentions, or a dot for other unread messages.
class UnreadMark extends StatelessWidget {
  const new({required this.unread, required this.mentions, super.key});

  final int unread;
  final int mentions;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    if (mentions > 0) {
      return ExcludeSemantics(
        child: Badge.count(count: mentions, maxCount: 99),
      );
    }
    if (unread == 0) return const SizedBox.shrink();
    return Container(
      width: 8,
      height: 8,
      margin: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(color: colors.text, shape: BoxShape.circle),
    );
  }
}
