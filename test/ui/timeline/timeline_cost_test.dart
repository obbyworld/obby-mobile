import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';
import 'package:obby_mobile/ui/timeline/timeline_scrubber.dart';

import 'timeline_rig.dart';

const _frame = Duration(milliseconds: 16);

typedef _Cost = ({int builds, int layouts, double milliseconds});

/// Runs [frame] and says what it cost.
Future<_Cost> _measure(Rig rig, Future<void> Function() frame) async {
  rig.counters
    ..builds = 0
    ..layouts = 0;
  final watch = Stopwatch()..start();
  await frame();
  return (
    builds: rig.counters.builds,
    layouts: rig.counters.layouts,
    milliseconds: watch.elapsedMicroseconds / 1000,
  );
}

void _print(String name, List<_Cost> costs) {
  final times = [for (final cost in costs) cost.milliseconds]..sort();
  int most(int Function(_Cost) of) => costs.map(of).reduce(max);
  double mean(int Function(_Cost) of) =>
      costs.map(of).reduce((a, b) => a + b) / costs.length;
  debugPrint(
    '$name: ${costs.length} frames, '
    'builds ${mean((c) => c.builds).toStringAsFixed(2)} a frame, '
    'at most ${most((c) => c.builds)}; '
    'layouts ${mean((c) => c.layouts).toStringAsFixed(2)} a frame, '
    'at most ${most((c) => c.layouts)}; '
    'median ${times[times.length ~/ 2].toStringAsFixed(2)} ms, '
    'slowest ${times.last.toStringAsFixed(2)} ms',
  );
}

void main() {
  Future<Rig> open(WidgetTester tester, {int count = 20000}) async {
    final rig = Rig(
      tester,
      items: lines(0, count - 1),
      controller: TimelineController(
        position: TimelinePosition(count ~/ 2, 0.1),
      ),
    )..useView();
    rig.range = TimelineRange.between(
      rig.items.first.time,
      rig.items.last.time,
    );
    await rig.show();
    await tester.pump();
    return rig;
  }

  for (final busy in [false, true]) {
    final name = busy ? 'a fling with live traffic' : 'a fling';
    testWidgets('$name builds and lays out each new row once', (tester) async {
      final rig = await open(tester);
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        6000,
      );
      final costs = <_Cost>[];
      var appended = 0;
      for (var frame = 0; frame < 150; frame++) {
        if (busy && frame % 10 == 5) {
          rig.items = [...rig.items, line(rig.items.last.id + 1)];
          appended++;
        }
        final before = rig.visible().first;
        costs.add(
          await _measure(rig, () async {
            await rig.show();
            await tester.pump(_frame);
          }),
        );
        final moved = (rig.topOf(before.id) ?? phone.height) - before.top;
        // The shortest row is 24 high, and a day can come with it.
        expect(costs.last.builds, lessThanOrEqualTo(moved / 24 + 2));
        expect(costs.last.layouts, lessThanOrEqualTo(costs.last.builds));
      }
      _print('$name, $appended items appended', costs);
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });
  }

  testWidgets('a jump costs the same at any depth', (tester) async {
    final rig = await open(tester);
    final random = Random(3);
    final costs = <_Cost>[];
    for (var jump = 0; jump < 60; jump++) {
      final id = random.nextInt(20000);
      costs.add(
        await _measure(rig, () async {
          await rig.controller.jumpToTime(timeOfLine(id));
          await tester.pump();
        }),
      );
      expect(rig.topOf(id), isNotNull);
      expect(costs.last.builds, lessThan(60));
    }
    _print('a jump to a random time in 20000 items', costs);
  });

  testWidgets('a scrub builds one screen of rows a frame', (tester) async {
    final rig = await open(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 50));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final thumb = find.byKey(TimelineScrubber.thumbKey);
    final finger = await tester.startGesture(tester.getCenter(thumb));
    final costs = <_Cost>[];
    for (var frame = 0; frame < 100; frame++) {
      await finger.moveBy(Offset(0, frame < 50 ? -7 : 11));
      costs.add(await _measure(rig, () => tester.pump(_frame)));
      expect(costs.last.builds, lessThan(60));
    }
    _print('a scrub through 20000 items', costs);
    await finger.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a new item costs little in a long list', (tester) async {
    final rig = await open(tester);
    await rig.controller.jumpToLatest();
    await tester.pump();
    final costs = <_Cost>[];
    for (var arrival = 0; arrival < 60; arrival++) {
      rig.items = [...rig.items, line(rig.items.last.id + 1)];
      costs.add(await _measure(rig, rig.show));
      expect(costs.last.builds, 1);
      expect(costs.last.layouts, 1);
    }
    _print('a new item under 20000 others', costs);
  });

  testWidgets('a long absence costs one screen of rows', (tester) async {
    final rig = await open(tester);
    await rig.controller.jumpToLatest();
    await tester.pump();
    rig.items = lines(0, 20500);
    final cost = await _measure(rig, rig.show);
    expect(cost.builds, lessThan(20));
  });

  testWidgets('only a change among the rows on screen builds them again', (
    tester,
  ) async {
    final rig = await open(tester);
    rig.items = [...lines(-100, -1), ...rig.items];
    expect((await _measure(rig, rig.show)).builds, 0);
    rig.items = [...rig.items, line(20000)];
    expect((await _measure(rig, rig.show)).builds, 0);

    final removed = rig.readRow() + 1;
    rig.items = [
      for (final item in rig.items)
        if (item.id != removed) item,
    ];
    final removal = await _measure(rig, rig.show);
    expect(removal.builds, inInclusiveRange(rig.visible().length, 20));
    _print('a removal on screen', [removal]);
  });
}
