import 'dart:math';

import 'package:obby_mobile/ui/timeline/partition_point.dart';

/// A stretch of history that takes a share of the scrubber's track.
typedef TimelineStretch = ({DateTime start, DateTime end, int weight});

/// The known history, whether its items are loaded or not.
///
/// With one stretch for each day and its number of messages as the weight, the
/// scrubber moves by message and quiet days take no room. With a single stretch
/// it moves by time.
class TimelineRange {
  /// Takes stretches that are in order and do not overlap.
  new(Iterable<TimelineStretch> stretches)
    : assert(stretches.isNotEmpty, 'A range needs a first and a last day'),
      _stretches = [...stretches] {
    var sum = 0;
    for (final stretch in _stretches) {
      _before.add(sum);
      sum += max(stretch.weight, 1);
    }
    _before.add(sum);
  }

  new between(DateTime first, DateTime last)
    : this([(start: first, end: last, weight: 1)]);

  final List<TimelineStretch> _stretches;
  final List<int> _before = [];

  DateTime get first => _stretches.first.start;
  DateTime get last => _stretches.last.end;

  /// Where [instant], in microseconds since the epoch, sits from 0 to 1.
  double fractionOf(int instant) {
    final started = partitionPoint(
      _stretches.length,
      (index) => _stretches[index].start.microsecondsSinceEpoch <= instant,
    );
    if (started == 0) return 0;
    final (:start, :end, weight: _) = _stretches[started - 1];
    final from = start.microsecondsSinceEpoch;
    final length = end.microsecondsSinceEpoch - from;
    final inside = length <= 0 ? 0.0 : (instant - from) / length;
    return _share(started - 1, inside.clamp(0, 1));
  }

  DateTime timeAt(double fraction) {
    final weight = fraction.clamp(0, 1) * _before.last;
    final index = min(
      partitionPoint(
        _stretches.length,
        (index) => _before[index + 1] <= weight,
      ),
      _stretches.length - 1,
    );
    final (:start, :end, weight: _) = _stretches[index];
    final inside =
        (weight - _before[index]) / (_before[index + 1] - _before[index]);
    return start.add(end.difference(start) * inside);
  }

  double _share(int index, double inside) =>
      (_before[index] + inside * (_before[index + 1] - _before[index])) /
      _before.last;
}
