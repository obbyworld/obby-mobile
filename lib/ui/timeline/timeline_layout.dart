import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';
import 'package:obby_mobile/ui/timeline/timeline_rows.dart';

/// Where a laid out row is, in scroll offsets.
@immutable
class TimelineSpan {
  const new({required this.key, required this.top, required this.extent});

  final Object key;
  final double top;
  final double extent;

  double get bottom => top + extent;
  bool get isItem => key is! TimelineDay;
}

/// Puts the point at `rowPoint` of a row on the point at `viewportPoint` of
/// the viewport. Both are fractions of a height.
typedef _Placement = ({Object key, double rowPoint, double viewportPoint});

/// Decides the scroll offset, so that nothing but a gesture moves the text.
///
/// The rows from `split` on grow down from scroll offset 0 and the rows above
/// it grow up from there. Each layout compares one row, the pin, with where it
/// was before, and moves the scroll offset by the difference.
class TimelineLayout extends ChangeNotifier {
  static const _followedRowsAtOnce = 30;

  /// Moves the scroll offset without treating it as a gesture.
  ValueSetter<double>? moveScrollOffset;

  VoidCallback? onGesture;

  /// Whether the newest row is the present.
  bool canFollow = true;

  /// Whether nothing older than the first row exists.
  bool holdsStart = true;

  TimelineRows _rows = TimelineRows.empty;
  TimelineIntent _intent = TimelineIntent.following;
  int _split = 0;
  int _generation = 0;

  double _pixels = 0;
  double _viewport = 0;
  double _min = 0;
  double _max = 0;
  double? _width;
  double? _nextWidth;

  List<TimelineSpan> _spans = const [];
  List<TimelineSpan> _spansAbove = const [];
  List<TimelineSpan> _spansBelow = const [];
  double _extentBelow = 0;
  double _trailingExtent = 0;

  _Placement? _placement;
  Object? _held;
  Object? _pin;
  double _pinTop = 0;
  double _pinExtent = 0;

  TimelineRows get rows => _rows;
  TimelineIntent get intent => _intent;
  int get split => _split;

  /// Changes when rows cross the split, so both slivers start over.
  int get generation => _generation;

  double get pixels => _pixels;
  double get viewport => _viewport;
  double get min => _min;
  double get max => _max;

  /// The rows of the last layout from top to bottom, on screen or near it.
  List<TimelineSpan> get spans => _spans;

  /// The first and last row of [spans]. Rows can move in the list without a new
  /// layout, so this looks them up each time.
  ({int first, int last})? get nearbyRows => _spans.isEmpty
      ? null
      : (
          first: _rows.rowOf(_spans.first.key)!,
          last: _rows.rowOf(_spans.last.key)!,
        );

  Iterable<TimelineSpan> get visibleItems => _spans.where(
    (span) =>
        span.isItem &&
        span.extent > 0 &&
        span.bottom > _pixels &&
        span.top < _pixels + _viewport,
  );

  TimelinePosition get position {
    if (_placement case final placement? when placement.rowPoint == 0) {
      return TimelinePosition(placement.key, placement.viewportPoint);
    }
    final pin = _pin;
    if (_intent == TimelineIntent.following || pin == null || _viewport == 0) {
      return const TimelinePosition.latest();
    }
    return TimelinePosition(pin, (_pinTop - _pixels) / _viewport);
  }

  void replaceRows(TimelineRows next) {
    final previous = _rows;
    final shift = _shiftOfHeldRows(previous, next);
    _rows = next;
    if (_intent == TimelineIntent.following && !canFollow) {
      _intent = TimelineIntent.free;
    }
    if (_intent == TimelineIntent.holding && next.rowOf(_held!) == null) {
      _intent = TimelineIntent.free;
    }

    if (_placement case final placement?) {
      final row = next.rowOf(placement.key);
      if (row != null) return _anchor(row, _pixels);
      _placement = null;
    }
    if (next.isEmpty) return _anchorAtEnd();

    final following = _intent == TimelineIntent.following;
    final appended = next.length - previous.length - (shift ?? 0);
    if (shift != null && (!following || appended <= _followedRowsAtOnce)) {
      _split += shift;
      final pin = _pinThatStays(previous, next);
      if (pin != null) _hold(pin.$1, pin.$2);
      return;
    }
    if (following) return _anchorAtEnd();

    final pin = _pinThatStays(previous, next);
    if (pin != null) {
      final (key, top) = pin;
      _hold(key, 0);
      return _anchor(next.rowOf(key)!, _pixels - top);
    }
    final readAt = _pin == null ? null : previous.rowOf(_pin!);
    final nearest = readAt == null
        ? null
        : next.lastItemRowAt(previous.timeAt(readAt));
    _place(nearest ?? _firstItemRow, viewportPoint: 0);
  }

  /// Returns false when the item is not among the rows.
  bool goTo(TimelinePosition position) {
    final id = position.id;
    if (id == null) return followLatest();
    final row = _rows.rowOf(id);
    if (row == null) return false;
    _intent = TimelineIntent.holding;
    _held = id;
    _place(row, viewportPoint: position.alignment);
    return true;
  }

  bool followLatest() {
    if (!canFollow) return false;
    _intent = TimelineIntent.following;
    _placement = null;
    _max = _pixels;
    _anchorAtEnd();
    return true;
  }

  /// Goes to the first item at or after [time]. When [exact], it returns false
  /// if there may be a closer one that is not among the rows.
  bool goToTime(DateTime time, double alignment, {required bool exact}) {
    if (_rows.isEmpty) return false;
    final instant = time.microsecondsSinceEpoch;
    final before = _rows.lastItemRowAt(instant - 1);
    final after = before == null ? _firstItemRow : _rows.nextItemRow(before);
    if (exact) {
      final mayMissOlder = before == null && _rows.timeAt(0) != instant;
      if (mayMissOlder && !holdsStart) return false;
      if (after == null && !canFollow) return false;
    }
    return goTo(TimelinePosition(_rows.keyAt(after ?? before!), alignment));
  }

  /// Shows the history at [fraction] of [range] at the same fraction of the
  /// viewport. Returns false when that part is not among the rows.
  bool scrubTo(TimelineRange range, double fraction) {
    if (_rows.isEmpty) return false;
    if (fraction >= 1 && canFollow) return followLatest();
    if (fraction < range.fractionOf(_rows.timeAt(0)) && !holdsStart) {
      return false;
    }
    final row =
        _rows.lastItemRowAt(range.timeAt(fraction).microsecondsSinceEpoch) ??
        _firstItemRow;
    final from = range.fractionOf(_rows.timeAt(row));
    final to = _fractionBelow(range, row);
    if (to == null && fraction > from) return false;
    final rowPoint = to == null || to <= from
        ? 0.0
        : ((fraction - from) / (to - from)).clamp(0.0, 1.0);
    _intent = TimelineIntent.free;
    _place(row, rowPoint: rowPoint, viewportPoint: fraction);
    return true;
  }

  /// A gesture moved the scroll offset.
  void moved(double pixels) {
    _pixels = pixels;
    _placement = null;
    _intent = canFollow && pixels >= _max - 0.5
        ? TimelineIntent.following
        : TimelineIntent.free;
    onGesture?.call();
  }

  void reportRows(
    List<TimelineSpan> spans, {
    required bool above,
    required double extent,
    required double width,
  }) {
    if (above) {
      _spansAbove = spans;
    } else {
      _spansBelow = spans;
      _extentBelow = extent;
    }
    _nextWidth = width;
  }

  // ignore: use_setters_to_change_properties, it is a report like reportRows
  void reportTrailingExtent(double extent) => _trailingExtent = extent;

  /// The framework moved the scroll offset together with the rows.
  void correctedBy(double correction) {
    _pinTop += correction;
    _max += correction;
  }

  /// How far the scroll offset has to move before this layout is right.
  double misplacement({
    required double min,
    required double pixels,
    required double viewport,
    required bool resting,
  }) {
    final max = _extentBelow + _trailingExtent - viewport;
    final lowest = math.min(min, max);
    final reflowed = _width != null && _width != _nextWidth;
    if (reflowed) _placeAfterReflow();
    _width = _nextWidth;
    final keepsShown = reflowed || _intent == TimelineIntent.holding;

    var target = pixels;
    if (_placement case final placement?) {
      final span = _laidOut(placement.key);
      if (span != null) {
        target =
            span.top +
            placement.rowPoint * span.extent -
            placement.viewportPoint * viewport;
      }
      target = target.clamp(lowest, max);
    } else if (_intent == TimelineIntent.following) {
      target = resting ? max : pixels + max - _max;
    } else {
      final span = _pin == null ? null : _laidOut(_pin!);
      if (span != null) {
        target = pixels + span.top - _pinTop;
        _pinTop = span.top;
        if (keepsShown && viewport < _viewport) {
          final shown = math.min(span.extent, viewport);
          target = math.max(target, span.top + shown - viewport);
        }
      }
      if (resting) target = target.clamp(lowest, max);
    }
    _min = lowest;
    _max = max;
    _viewport = viewport;
    _pixels = target;
    return target - pixels;
  }

  void commit({required bool resting}) {
    _placement = null;
    _spans = [..._spansAbove.reversed, ..._spansBelow];
    final atPresent = canFollow && resting && _pixels >= _max - 0.5;
    if (_intent == TimelineIntent.free && atPresent) {
      _intent = TimelineIntent.following;
    }
    final pin = _intent == TimelineIntent.holding
        ? _laidOut(_held!)
        : _readRow();
    if (pin != null) {
      _pin = pin.key;
      _pinTop = pin.top;
      _pinExtent = pin.extent;
    }
    notifyListeners();
  }

  /// Where the thumb of a scrubber over [range] belongs, from 0 to 1.
  ///
  /// It is the height at which the history on screen is the same fraction of
  /// the range as that height is of the viewport. So it is 0 at the start, 1
  /// at the end, and moves with every pixel in between.
  double? fractionIn(TimelineRange range) {
    final points = <(double, double)>[];
    for (final span in visibleItems) {
      final row = _rows.rowOf(span.key)!;
      final from = range.fractionOf(_rows.timeAt(row));
      final to = _fractionBelow(range, row) ?? from;
      final top = (span.top - _pixels) / _viewport;
      final height = span.extent / _viewport;
      for (final edge in [top, top + height]) {
        final y = edge.clamp(0.0, 1.0);
        points.add((y, from + (to - from) * (y - top) / height));
      }
    }
    if (points.isEmpty) return null;
    points.add((1, points.last.$2));
    var (y, value) = (0.0, points.first.$2);
    var result = value;
    for (final (nextY, nextValue) in points) {
      final before = value - y;
      final after = nextValue - nextY;
      if (before >= 0 && after <= 0) {
        final inside = before == after ? 1.0 : before / (before - after);
        result = y + (nextY - y) * inside;
      }
      (y, value) = (nextY, nextValue);
    }
    return result.clamp(0.0, 1.0);
  }

  int get _firstItemRow => _rows.isItem(0) ? 0 : 1;

  double? _fractionBelow(TimelineRange range, int row) {
    final next = _rows.nextItemRow(row);
    if (next != null) return range.fractionOf(_rows.timeAt(next));
    return canFollow ? 1 : null;
  }

  /// Until the next layout nobody knows where the ends are, so nothing stops a
  /// gesture before then.
  void _anchor(int split, double pixels, {double end = double.infinity}) {
    _split = split;
    _generation++;
    _pixels = pixels;
    _min = double.negativeInfinity;
    _max = end;
    _spans = const [];
    moveScrollOffset?.call(pixels);
  }

  void _anchorAtEnd() {
    final overscroll = math.max(_pixels - _max, 0);
    final end = _trailingExtent - _viewport;
    _anchor(_rows.length, end + overscroll, end: end);
  }

  void _place(int row, {required double viewportPoint, double rowPoint = 0}) {
    final key = _rows.keyAt(row);
    _placement = (key: key, rowPoint: rowPoint, viewportPoint: viewportPoint);
    _hold(key, 0);
    _anchor(row, -viewportPoint * _viewport);
  }

  void _hold(Object key, double top) {
    _pin = key;
    _pinTop = top;
  }

  TimelineSpan? _laidOut(Object key) {
    for (final span in _spansBelow) {
      if (span.key == key) return span;
    }
    for (final span in _spansAbove) {
      if (span.key == key) return span;
    }
    return null;
  }

  /// The row whose top stays when rows around it change their height: the first
  /// one that starts in the upper half, or the one that fills that half.
  TimelineSpan? _readRow() {
    TimelineSpan? first;
    for (final span in visibleItems) {
      first ??= span;
      if (span.top > _pixels + _viewport / 2) break;
      if (span.top >= _pixels - 0.5) return span;
    }
    return first;
  }

  /// A new width breaks lines elsewhere, so a row that starts above the
  /// viewport keeps the same share of its text above it.
  void _placeAfterReflow() {
    final pin = _pin;
    if (_placement != null ||
        pin == null ||
        _intent == TimelineIntent.following) {
      return;
    }
    final above = _pixels - _pinTop;
    if (above > 0.5 && _pinExtent > 0) {
      final rowPoint = above / _pinExtent;
      _placement = (key: pin, rowPoint: rowPoint, viewportPoint: 0);
    } else if (_intent == TimelineIntent.holding && _viewport > 0) {
      _placement = (key: pin, rowPoint: 0, viewportPoint: -above / _viewport);
    }
  }

  /// How far the rows held by the slivers moved in the list, or null when
  /// something changed among them.
  int? _shiftOfHeldRows(TimelineRows previous, TimelineRows next) {
    if (_spans.isEmpty) return null;
    final first = math.min(previous.rowOf(_spans.first.key)!, _split);
    final last = math.max(previous.rowOf(_spans.last.key)!, _split - 1);
    if (first >= previous.length) return null;
    final nextFirst = next.rowOf(previous.keyAt(first));
    if (nextFirst == null) return null;
    final shift = nextFirst - first;
    if (last + shift >= next.length) return null;
    for (var row = first; row <= last; row++) {
      if (previous.keyAt(row) != next.keyAt(row + shift)) return null;
    }
    return shift;
  }

  /// The row to hold on to while [previous] turns into [next].
  ///
  /// A row can lose or gain a header when the item above it changes, so a row
  /// with the same neighbour is a better hold.
  (Object, double)? _pinThatStays(TimelineRows previous, TimelineRows next) {
    for (final (key, top) in _pinCandidates()) {
      if (next.rowOf(key) == null) continue;
      if (previous.itemAbove(key) == next.itemAbove(key)) return (key, top);
      for (final span in visibleItems) {
        final isBelow =
            previous.itemAbove(span.key) == key &&
            next.itemAbove(span.key) == key;
        if (isBelow) return (span.key, span.top);
      }
      return (key, top);
    }
    return null;
  }

  Iterable<(Object, double)> _pinCandidates() sync* {
    final pin = _pin;
    if (pin == null) return;
    yield (pin, _pinTop);
    final visible = visibleItems.toList();
    for (final span in visible) {
      if (span.top > _pinTop) yield (span.key, span.top);
    }
    for (final span in visible.reversed) {
      if (span.top < _pinTop) yield (span.key, span.top);
    }
  }
}
