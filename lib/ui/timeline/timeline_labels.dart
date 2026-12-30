import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/timeline/timeline_layout.dart';
import 'package:obby_mobile/ui/timeline/timeline_rows.dart';

const _gap = 8.0;

String _nameOf(BuildContext context, DateTime day) {
  final now = DateTime.now();
  if (day == DateTime(now.year, now.month, now.day)) {
    return L10n.of(context).timelineToday;
  }
  if (day == DateTime(now.year, now.month, now.day - 1)) {
    return L10n.of(context).timelineYesterday;
  }
  final locale = Localizations.localeOf(context).toString();
  return DateFormat.yMMMMEEEEd(locale).format(day);
}

/// Keeps the room for a day between two items. [TimelineLabels] paints it.
class TimelineDayRow extends StatelessWidget {
  const new(this.day, {super.key});

  final TimelineDay day;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: _nameOf(context, day.start),
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _gap),
        child: Opacity(opacity: 0, child: Center(child: _DayLabel(day))),
      ),
    ),
  );
}

/// The days, which stick to the top, and the line above the unread items.
///
/// They are painted over the rows from the layout of the same frame, so they
/// take no room of their own and never lag behind.
class TimelineLabels extends StatelessWidget {
  const new({
    required this.layout,
    required this.stuckOpacity,
    required this.unreadId,
    super.key,
  });

  static const _rowsAroundSplit = 40;

  final TimelineLayout layout;
  final Animation<double> stuckOpacity;
  final Object? unreadId;

  /// The days on screen or near it, from top to bottom.
  static List<TimelineDay> daysNearby(TimelineLayout layout) {
    final TimelineLayout(:rows, :split) = layout;
    if (rows.isEmpty) return const [];
    final (:first, :last) =
        layout.nearbyRows ??
        (
          first: max(0, split - _rowsAroundSplit),
          last: min(rows.length - 1, split + _rowsAroundSplit),
        );
    return [
      rows.dayAt(first),
      for (var row = first + 1; row <= last; row++)
        if (rows.keyAt(row) case final TimelineDay day) day,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final days = daysNearby(layout);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Flow(
          delegate: _LabelsDelegate(layout, days, stuckOpacity, unreadId),
          children: [
            for (final day in days) _DayLabel(day, key: ValueKey(day)),
            const _UnreadLine(key: ValueKey('unread')),
          ],
        ),
      ),
    );
  }
}

class _LabelsDelegate extends FlowDelegate {
  new(this.layout, this.days, this.stuckOpacity, this.unreadId)
    : super(repaint: Listenable.merge([layout, stuckOpacity]));

  final TimelineLayout layout;
  final List<TimelineDay> days;
  final Animation<double> stuckOpacity;
  final Object? unreadId;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      i < days.length
      ? constraints.loosen()
      : BoxConstraints.tightFor(width: constraints.maxWidth);

  @override
  void paintChildren(FlowPaintingContext context) {
    final TimelineLayout(:spans, :pixels) = layout;
    if (spans.isEmpty) return;
    final tops = {for (final span in spans) span.key: span.top - pixels};

    if (tops[unreadId] case final top?) {
      final height = context.getChildSize(days.length)!.height;
      context.paintChild(
        days.length,
        transform: Matrix4.translationValues(0, top - height / 2, 0),
      );
    }

    var topOfNext = double.infinity;
    for (var i = days.length - 1; i >= 0; i--) {
      final size = context.getChildSize(i)!;
      final own = tops[days[i]];
      final top = own == null ? double.negativeInfinity : own + _gap;
      final stuck = top < _gap;
      final y = stuck ? min(_gap, topOfNext - _gap - size.height) : top;
      if (y < context.size.height && y > -size.height) {
        context.paintChild(
          i,
          transform: Matrix4.translationValues(
            (context.size.width - size.width) / 2,
            y,
            0,
          ),
          opacity: stuck ? stuckOpacity.value : 1,
        );
      }
      if (stuck) break;
      topOfNext = top;
    }
  }

  @override
  bool shouldRelayout(_LabelsDelegate oldDelegate) =>
      oldDelegate.days.length != days.length;

  @override
  bool shouldRepaint(_LabelsDelegate oldDelegate) => true;
}

class _DayLabel extends StatelessWidget {
  const new(this.day, {super.key});

  final TimelineDay day;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: ObbyColors.of(context).raised,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text(
        _nameOf(context, day.start),
        style: Theme.of(context).textTheme.labelMedium,
        textAlign: TextAlign.center,
      ),
    ),
  );
}

class _UnreadLine extends StatelessWidget {
  const new({super.key});

  static const _largestScale = 1.5;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Row(
      children: [
        Expanded(
          child: ColoredBox(color: colors.danger, child: _line),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.danger,
            borderRadius: const BorderRadiusDirectional.horizontal(
              start: Radius.circular(ObbyRadius.control),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              L10n.of(context).timelineNew,
              textScaler: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: _largestScale),
              style: Theme.of(context).textTheme.labelSmall!
                  .copyWith(color: colors.onAccent),
            ),
          ),
        ),
      ],
    );
  }

  static const _line = SizedBox(height: 1);
}
