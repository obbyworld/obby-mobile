import 'package:material_ui/material_ui.dart';

/// The height of a row that shows these [lines], and that a finger can hit.
double rowHeightOf(BuildContext context, List<TextStyle?> lines) {
  const padding = 6.0;
  final scaler = MediaQuery.textScalerOf(context);
  return lines
      .fold(
        2 * padding,
        (sum, style) => sum + scaler.scale(style!.fontSize!) * style.height!,
      )
      .clamp(kMinInteractiveDimension, double.infinity)
      .ceilToDouble();
}
