import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/timeline/partition_point.dart';

/// The key of the row that names a calendar day.
@immutable
class TimelineDay {
  const new(this.start);

  final DateTime start;

  @override
  bool operator ==(Object other) =>
      other is TimelineDay && other.start == start;

  @override
  int get hashCode => start.hashCode;
}

/// The items and the day rows between them, oldest first.
class TimelineRows {
  new _(this._keys, this._items, this._times, this._rowByKey);

  /// [nameFirstDay] adds the day above the oldest item. While older items may
  /// still arrive, that day can turn out to start further up.
  factory of(
    int count, {
    required Object Function(int item) idOf,
    required DateTime Function(int item) timeOf,
    required bool nameFirstDay,
  }) {
    final keys = <Object>[];
    final items = <int>[];
    final times = <int>[];
    final rowByKey = <Object, int>{};
    var latest = 0;
    var nextDay = 0;
    for (var item = 0; item < count; item++) {
      final id = idOf(item);
      if (rowByKey.containsKey(id)) {
        assert(false, 'Two timeline items share the id $id');
        continue;
      }
      final time = timeOf(item);
      latest = keys.isEmpty
          ? time.microsecondsSinceEpoch
          : max(latest, time.microsecondsSinceEpoch);
      if (keys.isEmpty || latest >= nextDay) {
        final local = time.toLocal();
        final day = TimelineDay(DateTime(local.year, local.month, local.day));
        if (keys.isNotEmpty || nameFirstDay) {
          rowByKey[day] = keys.length;
          keys.add(day);
          items.add(_dayRow);
          times.add(latest);
        }
        nextDay = DateTime(
          local.year,
          local.month,
          local.day + 1,
        ).microsecondsSinceEpoch;
      }
      rowByKey[id] = keys.length;
      keys.add(id);
      items.add(item);
      times.add(latest);
    }
    return TimelineRows._(keys, items, times, rowByKey);
  }

  static final empty = TimelineRows._(const [], const [], const [], const {});
  static const _dayRow = -1;

  final List<Object> _keys;
  final List<int> _items;
  final List<int> _times;
  final Map<Object, int> _rowByKey;

  int get length => _keys.length;
  bool get isEmpty => _keys.isEmpty;

  Object keyAt(int row) => _keys[row];
  int? rowOf(Object key) => _rowByKey[key];
  bool isItem(int row) => _items[row] != _dayRow;

  /// The index of the item in the host's list.
  int itemAt(int row) => _items[row];

  /// Microseconds since the epoch, never smaller than in the row above.
  int timeAt(int row) => _times[row];

  TimelineDay dayAt(int row) {
    final time = DateTime.fromMicrosecondsSinceEpoch(_times[row]);
    return TimelineDay(DateTime(time.year, time.month, time.day));
  }

  int? nextItemRow(int row) {
    final next = row + 1;
    if (next >= length) return null;
    return isItem(next) ? next : next + 1;
  }

  int? previousItemRow(int row) {
    final previous = row - 1;
    if (previous < 0) return null;
    if (isItem(previous)) return previous;
    return previous == 0 ? null : previous - 1;
  }

  Object? itemAbove(Object key) {
    final row = rowOf(key);
    final above = row == null ? null : previousItemRow(row);
    return above == null ? null : _keys[above];
  }

  /// The last item that is not newer than [instant].
  int? lastItemRowAt(int instant) {
    final after = partitionPoint(length, (row) => _times[row] <= instant);
    return after == 0 ? null : after - 1;
  }
}
