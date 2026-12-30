import 'package:material_ui/material_ui.dart';

const shiftDuration = Duration(milliseconds: 160);

/// Paints a row away from its laid out place and slides it when that changes,
/// so the list keeps its layout while rows part.
class ShiftedRow extends StatefulWidget {
  const new({
    required this.start,
    required this.shift,
    required this.slides,
    required this.child,
    super.key,
  });

  /// Where the list lays the row out.
  final double start;
  final double shift;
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

  double _offsetTo(double shift) =>
      _from + (shift - _from) * Curves.easeOutCubic.transform(_slide.value);

  @override
  void didUpdateWidget(ShiftedRow old) {
    super.didUpdateWidget(old);
    final relaid = old.start - widget.start;
    if (!widget.slides) {
      _from = widget.shift;
      _slide.value = 1;
    } else if (relaid + old.shift != widget.shift) {
      _from = relaid + _offsetTo(old.shift);
      _slide.forward(from: 0);
    } else {
      _from += relaid;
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
      offset: Offset(0, _offsetTo(widget.shift)),
      child: child,
    ),
    child: widget.child,
  );
}
