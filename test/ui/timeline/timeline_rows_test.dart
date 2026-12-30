import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/ui/timeline/timeline_rows.dart';

void main() {
  final noon = DateTime(2026, 3, 2, 12);
  final monday = TimelineDay(DateTime(2026, 3, 2));
  final tuesday = TimelineDay(DateTime(2026, 3, 3));

  TimelineRows rowsAt(List<DateTime> times, {bool nameFirstDay = true}) =>
      TimelineRows.of(
        times.length,
        idOf: (item) => 'id$item',
        timeOf: (item) => times[item],
        nameFirstDay: nameFirstDay,
      );

  List<Object> keysOf(TimelineRows rows) => [
    for (var row = 0; row < rows.length; row++) rows.keyAt(row),
  ];

  test('each day is named once, above its first item', () {
    final rows = rowsAt([
      noon,
      noon.add(const Duration(hours: 1)),
      noon.add(const Duration(hours: 20)),
    ]);
    expect(keysOf(rows), [monday, 'id0', 'id1', tuesday, 'id2']);
    expect(rows.dayAt(2), monday);
    expect(rows.dayAt(4), tuesday);
    expect(rows.itemAbove('id2'), 'id1');
    expect(rows.nextItemRow(2), 4);
  });

  test('the first day has no name while older items may arrive', () {
    final rows = rowsAt([noon], nameFirstDay: false);
    expect(keysOf(rows), ['id0']);
    expect(rows.dayAt(0), monday);
  });

  test('an item with an earlier time than the one above adds no day', () {
    final rows = rowsAt([
      noon.add(const Duration(days: 1)),
      noon,
      noon.add(const Duration(days: 1, hours: 1)),
    ]);
    expect(keysOf(rows), [tuesday, 'id0', 'id1', 'id2']);
    expect(rows.timeAt(2), rows.timeAt(1));
  });

  test('two items with one id are a mistake of the host', () {
    expect(
      () => TimelineRows.of(
        2,
        idOf: (_) => 'same',
        timeOf: (_) => noon,
        nameFirstDay: true,
      ),
      throwsAssertionError,
    );
  });
}
