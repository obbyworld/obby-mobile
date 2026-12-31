import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Colours for a name, next to the field that takes any other.
class ColorChoice extends StatelessWidget {
  const new({required this.chosen, required this.onChosen, super.key});

  final Color? chosen;
  final ValueChanged<String> onChosen;

  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      for (final color in ObbyColors.identity)
        IconButton(
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          tooltip: _hexOf(color),
          isSelected: color == chosen,
          onPressed: () => onChosen(_hexOf(color)),
          icon: Icon(Icons.circle, size: 32, color: color),
          selectedIcon: Icon(Icons.check_circle, size: 32, color: color),
        ),
    ],
  );

  static String _hexOf(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
}
