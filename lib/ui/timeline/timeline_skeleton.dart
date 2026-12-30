import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Covers the rows while the ones the reader asked for are on their way.
class TimelineSkeleton extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Semantics(
      label: L10n.of(context).timelineLoading,
      child: CustomPaint(
        painter: _SkeletonPainter(
          background: colors.chat,
          shape: colors.raised,
          direction: Directionality.of(context),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _SkeletonPainter extends CustomPainter {
  const new({
    required this.background,
    required this.shape,
    required this.direction,
  });

  static const _rowHeight = 72.0;
  static const _avatar = 20.0;
  static const _textStart = 68.0;
  static const _lineWidths = [0.7, 0.45, 0.85, 0.55, 0.65];

  final Color background;
  final Color shape;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    if (direction == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final paint = Paint()..color = shape;
    void line(double top, double width) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(_textStart, top, width, 12),
        const Radius.circular(6),
      ),
      paint,
    );
    for (var row = 0; row * _rowHeight < size.height; row++) {
      final top = row * _rowHeight;
      final room = size.width - _textStart - 16;
      canvas.drawCircle(Offset(36, top + 28), _avatar, paint);
      line(top + 12, room * 0.3);
      line(top + 36, room * _lineWidths[row % _lineWidths.length]);
    }
  }

  @override
  bool shouldRepaint(_SkeletonPainter oldDelegate) =>
      oldDelegate.background != background ||
      oldDelegate.shape != shape ||
      oldDelegate.direction != direction;
}
