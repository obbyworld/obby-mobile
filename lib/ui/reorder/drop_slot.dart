import 'package:flutter/widgets.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Draws the line that ties the items of a group to its header, on a stretch
/// of the list that is [size] large.
void paintGroupGuide(
  Canvas canvas,
  Size size, {
  required double indent,
  required Color color,
  required TextDirection direction,
}) {
  final x = switch (direction) {
    TextDirection.ltr => indent - 3,
    TextDirection.rtl => size.width - indent + 3,
  };
  canvas.drawRect(
    Rect.fromLTRB(x - 1, 0, x + 1, size.height),
    Paint()..color = color,
  );
}

/// Marks the gap that takes the dragged row, set in by [indent] when it lies
/// inside a group.
class DropSlotPainter extends CustomPainter {
  new({
    required this.scroll,
    required this.start,
    required this.extent,
    required this.indent,
    required this.padding,
    required this.direction,
    required this.color,
    required this.guideColor,
  }) : super(repaint: scroll);

  final ScrollController scroll;
  final double start;
  final double extent;
  final double indent;
  final EdgeInsets padding;
  final TextDirection direction;
  final Color color;
  final Color guideColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gap = Size(size.width - padding.horizontal, extent);
    canvas
      ..clipRect(Offset.zero & size)
      ..translate(padding.left, start - scroll.offset);
    if (indent > 0) {
      paintGroupGuide(
        canvas,
        gap,
        indent: indent,
        color: guideColor,
        direction: direction,
      );
    }
    final slot = switch (direction) {
      TextDirection.ltr => Rect.fromLTRB(indent, 0, gap.width, extent),
      TextDirection.rtl => Rect.fromLTRB(0, 0, gap.width - indent, extent),
    };
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        slot.deflate(1),
        const Radius.circular(ObbyRadius.control),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(DropSlotPainter old) =>
      old.start != start ||
      old.extent != extent ||
      old.indent != indent ||
      old.color != color ||
      old.guideColor != guideColor ||
      old.direction != direction ||
      old.padding != padding;
}
