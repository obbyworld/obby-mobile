import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// The handle between a docked list and the chat. Drag it, or tap it to switch
/// between the narrowest and the widest list.
class ListDivider extends StatefulWidget {
  const new({required this.value, required this.onChanged, super.key});

  static const width = 48.0;
  static const _step = 20.0;

  /// The width of the list at normal text size.
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<ListDivider> createState() => _ListDividerState();
}

class _ListDividerState extends State<ListDivider> {
  double _dragged = 0;

  bool get _isNarrow =>
      widget.value < (PaneLayout.minListWidth + PaneLayout.maxListWidth) / 2;

  void _resize(double width) => widget.onChanged(
    width.clamp(PaneLayout.minListWidth, PaneLayout.maxListWidth),
  );

  void _toggle() =>
      _resize(_isNarrow ? PaneLayout.maxListWidth : PaneLayout.minListWidth);

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    final outwards = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    final scale = textScaleOf(MediaQuery.of(context));
    return Center(
      child: Semantics(
        container: true,
        button: true,
        label: _isNarrow
            ? words.collapsedIconTapHint
            : words.expandedIconTapHint,
        value: '${widget.value.round()}',
        increasedValue: '${(widget.value + ListDivider._step).round()}',
        decreasedValue: '${(widget.value - ListDivider._step).round()}',
        onIncrease: () => _resize(widget.value + ListDivider._step),
        onDecrease: () => _resize(widget.value - ListDivider._step),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTap: _toggle,
            onHorizontalDragStart: (_) => _dragged = widget.value,
            onHorizontalDragUpdate: (details) {
              _dragged += details.delta.dx * outwards / scale;
              _resize(_dragged);
            },
            child: SizedBox(
              width: ListDivider.width,
              height: 96,
              child: Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: ObbyColors.of(context).muted,
                  ),
                  child: const SizedBox(width: 4, height: 48),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
