import 'dart:math';

import 'package:material_ui/material_ui.dart';

const _gap = 8.0;
const _narrowest = 148.0;

/// How many people stand beside each other and how high each is, so that they
/// are as large as they can be. Where they would get too small, they scroll.
({int columns, double height}) gridFor(int count, Size room) {
  ({int columns, double height}) divided(int columns, int rows) =>
      (columns: columns, height: (room.height - _gap * (rows - 1)) / rows);
  double widthOf(int columns) => (room.width - _gap * (columns - 1)) / columns;

  var best = divided(1, count);
  var largest = 0.0;
  for (var columns = 1; columns <= count; columns++) {
    final grid = divided(columns, (count / columns).ceil());
    final side = min(widthOf(columns), grid.height);
    if (side > largest) (best, largest) = (grid, side);
  }
  if (largest >= _narrowest * 3 / 4) return best;
  final columns = max(1, (room.width + _gap) ~/ (_narrowest + _gap));
  return (columns: columns, height: widthOf(columns) * 3 / 4);
}

/// Only what is on the screen is built, so only that is drawn.
class CallGrid extends StatelessWidget {
  const new({required this.count, required this.itemBuilder, super.key});

  final int count;
  final NullableIndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      if (count == 0) return const SizedBox.expand();
      final (:columns, :height) = gridFor(count, room.biggest);
      return GridView.builder(
        padding: EdgeInsets.zero,
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: max(height, 1),
          mainAxisSpacing: _gap,
          crossAxisSpacing: _gap,
        ),
        itemCount: count,
        itemBuilder: itemBuilder,
      );
    },
  );
}
