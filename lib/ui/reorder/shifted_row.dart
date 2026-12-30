import 'package:material_ui/material_ui.dart';

const shiftDuration = Duration(milliseconds: 160);

/// Paints a row away from its laid out place and slides it when that changes,
/// so the list keeps its layout while rows part.
class ShiftedRow extends StatefulWidget {
  const new({
    required this.start,
    required this.shift,
    required this.scrollCorrection,
    required this.axisDirection,
    required this.slides,
    required this.child,
    super.key,
  });

  /// Where the list lays the row out.
  final double start;
  final double shift;

  /// How far the list has scrolled by itself to keep its content in place.
  final double scrollCorrection;
  final AxisDirection axisDirection;
  final bool slides;
  final Widget child;

  @override
  State<ShiftedRow> createState() => _ShiftedRowState();
}

class _ShiftedRowState extends State<ShiftedRow>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: shiftDuration,
    value: 1,
  );
  double _from = 0;

  double get _offset =>
      _from +
      (widget.shift - _from) * Curves.easeOutCubic.transform(_slide.value);

  @override
  void didUpdateWidget(ShiftedRow old) {
    super.didUpdateWidget(old);
    final progress = Curves.easeOutCubic.transform(_slide.value);
    final shown = old.start + _from + (old.shift - _from) * progress;
    final scrolled = widget.scrollCorrection - old.scrollCorrection;
    final from = shown + scrolled - widget.start;
    final moved =
        old.start + old.shift + scrolled != widget.start + widget.shift;
    if (!widget.slides) {
      _from = widget.shift;
      _slide.value = 1;
    } else if (moved) {
      _from = from;
      _slide.forward(from: 0);
    } else {
      _from += scrolled + old.start - widget.start;
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _slide,
    builder: (context, child) => Transform.translate(
      offset: switch (widget.axisDirection) {
        AxisDirection.down => Offset(0, _offset),
        AxisDirection.up => Offset(0, -_offset),
        AxisDirection.right => Offset(_offset, 0),
        AxisDirection.left => Offset(-_offset, 0),
      },
      child: child,
    ),
    child: widget.child,
  );
}
