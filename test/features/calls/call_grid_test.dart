import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/features/calls/call_grid.dart';

void main() {
  test('people get as much room as they can', () {
    expect(gridFor(1, const Size(344, 600)).columns, 1);
    expect(gridFor(2, const Size(344, 600)), (columns: 1, height: 296.0));
    expect(gridFor(2, const Size(700, 300)).columns, 2);
    expect(gridFor(4, const Size(344, 600)).columns, 2);
  });

  test('a full call scrolls before people get too small', () {
    final phone = gridFor(25, const Size(344, 600));
    expect(phone.columns, 2);
    expect(phone.height * 13, greaterThan(600));
    final tablet = gridFor(25, const Size(1100, 700));
    expect(tablet.columns, inInclusiveRange(5, 7));
  });

  test('a room without any height is no problem', () {
    expect(gridFor(3, Size.zero).columns, 1);
  });
}
