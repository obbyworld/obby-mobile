import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';

void main() {
  final monday = DateTime(2026, 3, 2);
  final range = TimelineRange([
    (start: monday, end: monday.add(const Duration(hours: 10)), weight: 30),
    (
      start: monday.add(const Duration(days: 40)),
      end: monday.add(const Duration(days: 40, hours: 2)),
      weight: 10,
    ),
  ]);
  double at(DateTime time) => range.fractionOf(time.microsecondsSinceEpoch);

  test('a busy day takes more of the track than a quiet one', () {
    expect(at(monday.add(const Duration(hours: 5))), closeTo(0.375, 1e-9));
    expect(at(monday.add(const Duration(days: 40, hours: 1))), 0.875);
  });

  test('time without messages takes no room', () {
    expect(at(monday.add(const Duration(days: 1))), 0.75);
    expect(at(monday.add(const Duration(days: 39))), 0.75);
  });

  test('time outside of the range is at its ends', () {
    expect(at(monday.subtract(const Duration(days: 1))), 0);
    expect(at(monday.add(const Duration(days: 400))), 1);
  });

  test('a place on the track and its time lead to each other', () {
    for (var step = 0; step <= 100; step++) {
      expect(at(range.timeAt(step / 100)), closeTo(step / 100, 1e-9));
    }
  });

  test('a range of one moment has a time everywhere', () {
    final moment = TimelineRange.between(monday, monday);
    expect(moment.timeAt(0.5), monday);
    expect(moment.fractionOf(monday.microsecondsSinceEpoch), 0);
  });
}
