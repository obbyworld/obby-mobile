import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/timeline/timeline_layout.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';

/// A thumb of fixed size over the known history. The date beside it is also a
/// button that opens a day picker.
///
/// Its range is the one it had when it became visible, so the thumb only moves
/// with the text or the finger.
class TimelineScrubber extends StatefulWidget {
  const new({
    required this.layout,
    required this.range,
    required this.opacity,
    required this.pending,
    required this.showsDate,
    required this.onTouch,
    required this.onScrub,
    required this.onRelease,
    required this.onPickDay,
    super.key,
  });

  static const ValueKey<String> thumbKey = ValueKey('timeline-thumb');
  static const ValueKey<String> dateKey = ValueKey('timeline-date');

  final TimelineLayout layout;
  final TimelineRange range;
  final Animation<double> opacity;

  /// Where the finger wants to be, until the list is there.
  final ValueListenable<double?> pending;

  final bool showsDate;

  final VoidCallback onTouch;
  final void Function(TimelineRange range, double fraction) onScrub;
  final VoidCallback onRelease;
  final ValueChanged<DateTime> onPickDay;

  @override
  State<TimelineScrubber> createState() => _TimelineScrubberState();
}

class _TimelineScrubberState extends State<TimelineScrubber> {
  static const _step = 0.05;
  static const _daysToTickByMonth = 60;

  late TimelineRange _range = widget.range;
  late DateTime _day = _dayAt(_fraction);
  double _grab = 0;
  bool _dayIsDue = false;

  /// Where the finger was last, and where the list says that this is. The two
  /// differ a little around a pause in the history, so the thumb goes on from
  /// where it was let go.
  double? _held;
  double? _found;

  double get _fraction {
    if (widget.pending.value case final pending?) return pending;
    final now = widget.layout.fractionIn(_range);
    final held = _held;
    if (now == null || held == null) return now ?? held ?? 1;
    final found = _found ??= now;
    if (now < found) return held * now / found;
    if (now > found) return 1 - (1 - held) * (1 - now) / (1 - found);
    return held;
  }

  void _hold() {
    final pending = widget.pending.value;
    if (pending == null) return;
    _held = pending;
    _found = null;
  }

  @override
  void initState() {
    super.initState();
    widget.layout.addListener(_updateDayAfterFrame);
    widget.pending.addListener(_hold);
    widget.opacity.addStatusListener(_adoptRangeWhenHidden);
  }

  @override
  void didUpdateWidget(TimelineScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    _adoptRangeWhenHidden(widget.opacity.status);
  }

  @override
  void dispose() {
    widget.layout.removeListener(_updateDayAfterFrame);
    widget.pending.removeListener(_hold);
    widget.opacity.removeStatusListener(_adoptRangeWhenHidden);
    super.dispose();
  }

  void _adoptRangeWhenHidden(AnimationStatus status) {
    if (status.isDismissed ||
        MediaQuery.accessibleNavigationOf(context) &&
            widget.pending.value == null) {
      _range = widget.range;
      _held = null;
    }
  }

  DateTime _dayAt(double fraction) =>
      DateUtils.dateOnly(_range.timeAt(fraction).toLocal());

  void _updateDayAfterFrame() {
    if (_dayIsDue || widget.opacity.isDismissed) return;
    _dayIsDue = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _dayIsDue = false;
      if (mounted) _showDay(_dayAt(_fraction));
    });
  }

  void _showDay(DateTime day) {
    if (day != _day) setState(() => _day = day);
  }

  double get _track => context.size!.height - kMinInteractiveDimension;

  void _touch(DragDownDetails details) {
    widget.onTouch();
    _grab = details.localPosition.dy;
  }

  void _drag(DragUpdateDetails details) {
    if (_track <= 0) return;
    final box = context.findRenderObject()! as RenderBox;
    final top = box.globalToLocal(details.globalPosition).dy - _grab;
    _scrubTo((top / _track).clamp(0.0, 1.0));
  }

  void _scrubTo(double fraction) {
    final day = _dayAt(fraction);
    final span = _range.last.difference(_range.first).inDays;
    final crossed = span > _daysToTickByMonth
        ? !DateUtils.isSameMonth(day, _day)
        : day != _day;
    if (crossed) unawaited(HapticFeedback.selectionClick());
    widget.onScrub(_range, fraction);
    _showDay(day);
  }

  void _stepBy(double step) {
    widget.onTouch();
    _scrubTo((_fraction + step).clamp(0.0, 1.0));
    widget.onRelease();
  }

  Future<void> _pickDay() async {
    final first = DateUtils.dateOnly(_range.first.toLocal());
    final last = DateUtils.dateOnly(_range.last.toLocal());
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate: _day,
    );
    if (picked != null && mounted) widget.onPickDay(picked);
  }

  @override
  Widget build(BuildContext context) => Flow(
    delegate: _ScrubberDelegate(
      fraction: () => _fraction,
      opacity: widget.opacity,
      direction: Directionality.of(context),
      moves: Listenable.merge([widget.layout, widget.pending]),
    ),
    children: [_buildThumb(context), if (widget.showsDate) _buildDate(context)],
  );

  String _nameOf(DateTime day) =>
      DateFormat.yMMMd(Localizations.localeOf(context).toString()).format(day);

  Widget _buildThumb(BuildContext context) => Semantics(
    slider: true,
    label: L10n.of(context).timelineDate,
    value: _nameOf(_day),
    increasedValue: _nameOf(_dayAt((_fraction + _step).clamp(0, 1))),
    decreasedValue: _nameOf(_dayAt((_fraction - _step).clamp(0, 1))),
    onIncrease: () => _stepBy(_step),
    onDecrease: () => _stepBy(-_step),
    child: RawGestureDetector(
      key: TimelineScrubber.thumbKey,
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: {
        _ThumbDragRecognizer:
            GestureRecognizerFactoryWithHandlers<_ThumbDragRecognizer>(
              _ThumbDragRecognizer.new,
              (recognizer) => recognizer
                ..onDown = _touch
                ..onUpdate = _drag
                ..onEnd = ((_) => widget.onRelease())
                ..onCancel = widget.onRelease,
            ),
      },
      child: SizedBox.square(
        dimension: kMinInteractiveDimension,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: ObbyColors.of(context).muted,
                shape: const StadiumBorder(),
              ),
              child: const SizedBox(width: 6, height: 40),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildDate(BuildContext context) => Tooltip(
    message: L10n.of(context).timelineChooseDay,
    child: TextButton(
      key: TimelineScrubber.dateKey,
      onPressed: _pickDay,
      style: TextButton.styleFrom(
        backgroundColor: ObbyColors.of(context).raised,
        foregroundColor: ObbyColors.of(context).text,
        textStyle: Theme.of(context).textTheme.labelLarge,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Text(_nameOf(_day)),
    ),
  );
}

/// Takes the finger from its first pixel, so the thumb never trails it.
class _ThumbDragRecognizer extends VerticalDragGestureRecognizer {
  new() {
    dragStartBehavior = DragStartBehavior.down;
  }

  @override
  DeviceGestureSettings get gestureSettings =>
      const DeviceGestureSettings(touchSlop: 0);
}

class _ScrubberDelegate extends FlowDelegate {
  new({
    required this.fraction,
    required this.opacity,
    required this.direction,
    required this.moves,
  }) : super(repaint: Listenable.merge([moves, opacity]));

  final ValueGetter<double> fraction;
  final Animation<double> opacity;
  final TextDirection direction;
  final Listenable moves;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    if (opacity.value == 0) return;
    final thumb = context.getChildSize(0)!;
    final top = fraction() * (context.size.height - thumb.height);
    final rightToLeft = direction == TextDirection.rtl;
    final thumbLeft = rightToLeft ? 0.0 : context.size.width - thumb.width;
    void paint(int child, double left, double top) => context.paintChild(
      child,
      transform: Matrix4.translationValues(left, top, 0),
      opacity: opacity.value,
    );
    paint(0, thumbLeft, top);
    if (context.childCount == 1) return;
    final date = context.getChildSize(1)!;
    paint(
      1,
      rightToLeft ? thumb.width : thumbLeft - date.width,
      top + (thumb.height - date.height) / 2,
    );
  }

  @override
  bool shouldRepaint(_ScrubberDelegate oldDelegate) => true;
}
