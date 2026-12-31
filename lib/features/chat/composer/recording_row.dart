import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/voice_recording.dart';
import 'package:obby_mobile/ui/clock_text.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// How long a recording is by now, and how loud it was.
class RecordingRow extends StatelessWidget {
  const new(this.recording, {super.key});

  final VoiceRecording recording;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return ListenableBuilder(
      listenable: recording,
      builder: (context, _) => Row(
        spacing: 8,
        children: [
          Icon(
            Icons.fiber_manual_record_rounded,
            size: 12,
            color: recording.isOver ? colors.muted : colors.danger,
          ),
          Text(
            clockText(recording.length),
            style: Theme.of(context).textTheme.bodyMedium!
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          Expanded(
            child: CustomPaint(
              size: const Size.fromHeight(32),
              painter: _Levels(
                recording.levels,
                count: recording.levels.length,
                color: colors.accent,
                direction: Directionality.of(context),
              ),
            ),
          ),
          const SizedBox(),
        ],
      ),
    );
  }
}

/// One bar for each level, with the newest at the end of the line.
class _Levels extends CustomPainter {
  const new(
    this.levels, {
    required this.count,
    required this.color,
    required this.direction,
  });

  final List<double> levels;

  /// The list grows, so its length tells whether there is more to paint.
  final int count;
  final Color color;
  final TextDirection direction;

  static const _width = 3.0;
  static const _step = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = _width
      ..strokeCap = StrokeCap.round;
    final shown = min(count, size.width ~/ _step);
    for (var i = 0; i < shown; i++) {
      final fromEnd = _width / 2 + i * _step;
      final x = direction == .rtl ? fromEnd : size.width - fromEnd;
      final half = levels[count - 1 - i] * (size.height - _width) / 2;
      final middle = size.height / 2;
      canvas.drawLine(
        Offset(x, middle - half),
        Offset(x, middle + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Levels old) =>
      count != old.count || color != old.color || direction != old.direction;
}
