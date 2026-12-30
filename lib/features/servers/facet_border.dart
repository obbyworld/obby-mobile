import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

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
class FacetClipper extends CustomClipper<Path> {
  const new({required this.sharpness});

  final double sharpness;

  @override
  Path getClip(Size size) {
    final points = facetPoints(size, sharpness);
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var corner = 0; corner < 4; corner++) {
      final from = points[corner * 2];
      final to = points[corner * 2 + 1];
      final control = Offset.lerp(
        _on(size, _corners[corner]),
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
  bool shouldReclip(FacetClipper old) => old.sharpness != sharpness;
}

/// The two ends of each corner, clockwise from the left edge.
List<Offset> facetPoints(Size size, double sharpness) {
  double cut(double facet) => lerpDouble(_roundness, facet, sharpness)!;
  final [topLeft, topRight, bottomRight, bottomLeft] = [
    for (final (enter, leave) in _cuts) (cut(enter), cut(leave)),
  ];
  return [
    _on(size, Offset(0, topLeft.$1)),
    _on(size, Offset(topLeft.$2, 0)),
    _on(size, Offset(1 - topRight.$1, 0)),
    _on(size, Offset(1, topRight.$2)),
    _on(size, Offset(1, 1 - bottomRight.$1)),
    _on(size, Offset(1 - bottomRight.$2, 1)),
    _on(size, Offset(bottomLeft.$1, 1)),
    _on(size, Offset(0, 1 - bottomLeft.$2)),
  ];
}

Offset _on(Size size, Offset share) =>
    Offset(share.dx * size.width, share.dy * size.height);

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
    final outer = facetPoints(size, sharpness);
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
