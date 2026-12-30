import 'package:flutter/widgets.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const _lineWidth = 3.0;

/// Marks the gap that takes the dragged row: a tinted slot with a line at its
/// start, set in by [indent] when it lies inside a group.
class DropSlotPainter extends CustomPainter {
  new({
    required this.scroll,
    required this.start,
    required this.extent,
    required this.indent,
    required this.padding,
    required this.axisDirection,
    required this.textDirection,
    required this.color,
  }) : super(repaint: scroll);

  final ScrollController scroll;
  final double start;
  final double extent;
  final double indent;
  final EdgeInsets padding;
  final AxisDirection axisDirection;
  final TextDirection textDirection;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final position = start - scroll.offset;
    final slot = switch (axisDirection) {
      AxisDirection.right => Rect.fromLTRB(
        position,
        padding.top,
        position + extent,
        size.height - padding.bottom,
      ),
      AxisDirection.left => Rect.fromLTRB(
        size.width - position - extent,
        padding.top,
        size.width - position,
        size.height - padding.bottom,
      ),
      AxisDirection.down || AxisDirection.up => Rect.fromLTRB(
        padding.left + (textDirection == TextDirection.ltr ? indent : 0),
        position,
        size.width -
            padding.right -
            (textDirection == TextDirection.rtl ? indent : 0),
        position + extent,
      ),
    };
    final line = switch (axisDirection) {
      AxisDirection.down ||
      AxisDirection.up => slot.topLeft & Size(slot.width, _lineWidth),
      AxisDirection.right => slot.topLeft & Size(_lineWidth, slot.height),
      AxisDirection.left => Rect.fromLTWH(
        slot.right - _lineWidth,
        slot.top,
        _lineWidth,
        slot.height,
      ),
    };
    final shape = RRect.fromRectAndRadius(
      slot.deflate(1),
      const Radius.circular(ObbyRadius.control),
    );
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRRect(shape, Paint()..color = color.withValues(alpha: 0.18))
      ..drawRRect(
        RRect.fromRectAndRadius(line, const Radius.circular(_lineWidth)),
        Paint()..color = color,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(DropSlotPainter old) =>
      old.start != start ||
      old.extent != extent ||
      old.indent != indent ||
      old.color != color ||
      old.axisDirection != axisDirection ||
      old.textDirection != textDirection ||
      old.padding != padding;
}
