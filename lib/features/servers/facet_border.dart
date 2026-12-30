import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';

/// Where the stone is cut, as shares of its side: the length each corner loses
/// along the edge it starts on and along the edge it ends on, clockwise from
/// the top left.
const _cuts = [(0.34, 0.24), (0.20, 0.38), (0.36, 0.22), (0.18, 0.32)];
const _roundness = 0.28;
const List<Offset> _corners = [
  Offset.zero,
  Offset(1, 0),
  Offset(1, 1),
  Offset(0, 1),
];

/// A rounded square at [sharpness] 0 that turns into a cut stone at 1.
///
/// Both shapes have the same eight points, so every shape between them is as
/// crisp as the two ends.
class FacetBorder extends ShapeBorder {
  const new({required this.sharpness});

  final double sharpness;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final points = facetPoints(rect, sharpness);
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var corner = 0; corner < 4; corner++) {
      final from = points[corner * 2];
      final to = points[corner * 2 + 1];
      final control = Offset.lerp(
        _on(rect, _corners[corner]),
        (from + to) / 2,
        sharpness,
      )!;
      final next = points[(corner * 2 + 2) % 8];
      path
        ..conicTo(control.dx, control.dy, to.dx, to.dy, sqrt1_2)
        ..lineTo(next.dx, next.dy);
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is FacetBorder && other.sharpness == sharpness;

  @override
  int get hashCode => sharpness.hashCode;
}

/// The two ends of each corner, clockwise from the left edge.
List<Offset> facetPoints(Rect rect, double sharpness) {
  double cut(double facet) => lerpDouble(_roundness, facet, sharpness)!;
  final [topLeft, topRight, bottomRight, bottomLeft] = [
    for (final (enter, leave) in _cuts) (cut(enter), cut(leave)),
  ];
  return [
    _on(rect, Offset(0, topLeft.$1)),
    _on(rect, Offset(topLeft.$2, 0)),
    _on(rect, Offset(1 - topRight.$1, 0)),
    _on(rect, Offset(1, topRight.$2)),
    _on(rect, Offset(1, 1 - bottomRight.$1)),
    _on(rect, Offset(1 - bottomRight.$2, 1)),
    _on(rect, Offset(bottomLeft.$1, 1)),
    _on(rect, Offset(0, 1 - bottomLeft.$2)),
  ];
}

Offset _on(Rect rect, Offset share) =>
    rect.topLeft + Offset(share.dx * rect.width, share.dy * rect.height);

/// Shades the planes between the edge of the stone and its flat top, lit from
/// the top left.
class FacetPlanesPainter extends CustomPainter {
  const new({required this.sharpness});

  static const _top = 0.7;
  static final Offset _light = Offset.fromDirection(-3 * pi / 4);

  final double sharpness;

  @override
  void paint(Canvas canvas, Size size) {
    if (sharpness == 0) return;
    final outer = facetPoints(Offset.zero & size, sharpness);
    final center = size.center(Offset.zero);
    final inner = [for (final point in outer) center + (point - center) * _top];
    for (var i = 0; i < outer.length; i++) {
      final next = (i + 1) % outer.length;
      final edge = outer[next] - outer[i];
      final normal = Offset(edge.dy, -edge.dx) / edge.distance;
      final light = normal.dx * _light.dx + normal.dy * _light.dy;
      canvas.drawPath(
        Path()
          ..addPolygon([outer[i], outer[next], inner[next], inner[i]], true),
        Paint()..color = _shade(light),
      );
    }
  }

  Color _shade(double light) => light > 0
      ? Color.fromRGBO(255, 255, 255, 0.42 * light * sharpness)
      : Color.fromRGBO(10, 8, 30, -0.38 * light * sharpness);

  @override
  bool shouldRepaint(FacetPlanesPainter old) => old.sharpness != sharpness;
}
