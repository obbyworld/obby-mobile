import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';

void main() {
  HistoryGaps gaps(List<HistoryGap> all) => HistoryGaps(all);

  test('gaps that overlap become one', () {
    final all = gaps(const [])
        .recorded((fromMs: 10, toMs: 20))
        .recorded((fromMs: 15, toMs: 30));
    expect(all.all, const [HistoryGap(10, 30)]);
  });

  test('the end of a gap moves back once we know it better', () {
    final all = gaps(const [HistoryGap(5, 10, isLost: true)])
        .recorded((fromMs: 5, toMs: 40))
        .recorded((fromMs: 5, toMs: 30));
    expect(all.all, const [
      HistoryGap(5, 10, isLost: true),
      HistoryGap(10, 30),
    ]);
  });

  test('gaps with a known message between them stay apart', () {
    final all = gaps(const [HistoryGap(10, 20)])
        .recorded((fromMs: 20, toMs: 30));
    expect(all.all, const [HistoryGap(10, 20), HistoryGap(20, 30)]);
  });

  test('a gap over several others takes them all in', () {
    final all = gaps(const [HistoryGap(10, 20), HistoryGap(30, 40)])
        .recorded((fromMs: 15, toMs: 35));
    expect(all.all, const [HistoryGap(10, 40)]);
  });

  test('filling the middle leaves both ends open', () {
    final all = gaps(const [HistoryGap(10, 50)]).filled((fromMs: 20, toMs: 30));
    expect(all.all, const [HistoryGap(10, 20), HistoryGap(30, 50)]);
  });

  test('filling all of it closes it', () {
    final all = gaps(const [HistoryGap(10, 50)]).filled((fromMs: 10, toMs: 50));
    expect(all.all, isEmpty);
  });

  test('nothing fits between two milliseconds in a row', () {
    expect(gaps(const [HistoryGap(9, 10)]).all, isEmpty);
    expect(gaps(const []).recorded((fromMs: 9, toMs: 10)).all, isEmpty);
    final all = gaps(const [HistoryGap(10, 50)]).filled((fromMs: 11, toMs: 49));
    expect(all.all, isEmpty);
  });

  test('a stretch the server lost is not asked for again', () {
    final all = gaps(const [HistoryGap(10, 50)])
        .lost((fromMs: 10, toMs: 50))
        .recorded((fromMs: 5, toMs: 60));
    expect(all.all, const [
      HistoryGap(5, 10),
      HistoryGap(10, 50, isLost: true),
      HistoryGap(50, 60),
    ]);
  });
}
