import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';

import 'timeline_rig.dart';

const _frame = Duration(milliseconds: 16);
const _still = 0.01;

/// Runs [change], then checks the row at [id] in each of the next frames.
Future<void> expectStill(
  Rig rig,
  int id,
  Future<void> Function() change, {
  int frames = 8,
}) async {
  final before = rig.topOf(id)!;
  await change();
  for (var frame = 0; frame < frames; frame++) {
    expect(
      rig.topOf(id),
      closeTo(before, _still),
      reason: 'row $id, frame $frame',
    );
    await rig.tester.pump(_frame);
  }
}

/// Runs [change], then checks in each of the next frames that the newest row
/// ends where it did.
Future<void> expectAtBottom(
  Rig rig,
  Future<void> Function() change, {
  int frames = 8,
}) async {
  double gap() => rig.height - rig.bottomOf(rig.items.last.id);
  final before = gap();
  await change();
  for (var frame = 0; frame < frames; frame++) {
    expect(gap(), closeTo(before, _still), reason: 'frame $frame');
    await rig.tester.pump(_frame);
  }
}

typedef _Change = Future<void> Function(Rig rig);

/// Changes around the reader, by what a reader would call them.
final Map<String, _Change> _changes = {
  'an older page': (rig) => rig.replace([...lines(-100, -1), ...rig.items]),
  'one new item': (rig) =>
      rig.replace([...rig.items, line(rig.items.last.id + 1)]),
  'many new items': (rig) => rig.replace([
    ...rig.items,
    ...lines(rig.items.last.id + 1, rig.items.last.id + 200),
  ]),
  'a filled gap above': (rig) {
    final read = rig.readRow();
    return rig.replace([
      for (final item in rig.items) ...[
        if (item.id == read - 1)
          for (var i = 1; i < 60; i++)
            Line(100000 + i, timeOfLine(read - 2 + i / 100)),
        item,
      ],
    ]);
  },
  'a filled gap below': (rig) {
    final read = rig.readRow();
    return rig.replace([
      for (final item in rig.items) ...[
        item,
        if (item.id == read)
          for (var i = 1; i < 60; i++)
            Line(200000 + i, timeOfLine(read + i / 100)),
      ],
    ]);
  },
  'removed items around the read one': (rig) {
    final read = rig.readRow();
    return rig.replace([
      for (final item in rig.items)
        if (item.id == read || (item.id - read).abs() > 4) item,
    ]);
  },
  'an edit above': (rig) {
    final edited = rig.readRow() - 1;
    return rig.replace([
      for (final item in rig.items)
        if (item.id == edited) line(item.id, version: 1) else item,
    ]);
  },
  'late images on both sides': (rig) async {
    final read = rig.readRow();
    for (var id = read - 12; id < read + 12; id++) {
      if (id % 11 == 3 && id != read) rig.imageOf(id).value += 173;
    }
    await rig.tester.pump();
  },
  'the keyboard': (rig) async {
    for (var height = 0.0; height <= 320; height += 40) {
      rig.keyboard = height;
      await rig.show();
    }
  },
  'the keyboard, open and closed again': (rig) async {
    rig.keyboard = 320;
    await rig.show();
    rig.keyboard = 0;
    await rig.show();
  },
};

void main() {
  Future<Rig> open(WidgetTester tester, {TimelinePosition? position}) async {
    final rig = Rig(
      tester,
      items: lines(0, 3999),
      controller: TimelineController(
        position: position ?? const TimelinePosition.latest(),
      ),
    )..useView();
    await rig.show();
    await tester.pump();
    return rig;
  }

  group('while following the bottom,', () {
    for (final MapEntry(key: name, value: change) in _changes.entries) {
      testWidgets('$name keeps the newest item at the bottom', (tester) async {
        final rig = await open(tester);
        await expectAtBottom(rig, () => change(rig));
        expect(rig.controller.intent, TimelineIntent.following);
      });
    }
  });

  group('while holding an item,', () {
    for (final MapEntry(key: name, value: change) in _changes.entries) {
      testWidgets('$name leaves it where it is', (tester) async {
        final rig = await open(tester);
        expect(await rig.controller.jumpTo(2005, alignment: 0.05), isTrue);
        await tester.pump();
        expect(rig.topOf(2005), closeTo(40, _still));
        expect(rig.readRow(), 2005);
        await expectStill(rig, 2005, () => change(rig));
        expect(rig.controller.intent, TimelineIntent.holding);
      });
    }
  });

  for (final (direction, offset) in [('up', 900.0), ('down', -900.0)]) {
    group('after scrolling $direction from an item,', () {
      for (final MapEntry(key: name, value: change) in _changes.entries) {
        testWidgets('$name leaves the read item where it is', (tester) async {
          final rig = await open(
            tester,
            position: const TimelinePosition(2000, 0.1),
          );
          await tester.drag(find.byType(CustomScrollView), Offset(0, offset));
          await tester.pumpAndSettle();
          expect(rig.controller.intent, TimelineIntent.free);
          final read = rig.readRow();
          await expectStill(rig, read, () => change(rig));
          expect(rig.controller.intent, TimelineIntent.free);
        });
      }
    });
  }

  testWidgets('nothing moves while a finger rests on the text', (tester) async {
    final rig = await open(tester, position: const TimelinePosition(2000, 0.1));
    final finger = await tester.startGesture(const Offset(200, 400));
    await finger.moveBy(const Offset(0, 100));
    await tester.pump(_frame);
    for (final change in _changes.values) {
      await expectStill(rig, rig.readRow(), () => change(rig), frames: 2);
    }
    await finger.up();
  });

  for (final (name, count) in [
    ('a message', 1),
    ('a crowd of messages', 200),
  ]) {
    testWidgets('$name under a finger waits until it lifts', (tester) async {
      final rig = await open(tester);
      final finger = await tester.startGesture(const Offset(200, 400));
      await expectStill(
        rig,
        rig.readRow(),
        () => rig.replace(lines(0, 3999 + count)),
        frames: 60,
      );
      expect(rig.controller.intent, TimelineIntent.following);
      await finger.up();
      await tester.pump(_frame);
      expect(rig.bottomOf(3999 + count), closeTo(phone.height - 8, _still));
    });
  }

  testWidgets('a long press on another control also holds the text', (
    tester,
  ) async {
    var pressed = 0;
    final rig = await open(tester);
    rig.itemBuilder = (context, line) => GestureDetector(
      onLongPress: () => pressed = line.id,
      child: rig.buildLine(context, line),
    );
    await rig.show();
    final read = rig.readRow();
    final finger = await tester.startGesture(tester.getCenter(rig.row(read)));
    await tester.pump(const Duration(seconds: 1));
    expect(pressed, read);
    await expectStill(rig, read, () => rig.replace(lines(0, 4000)));
    await finger.up();
    await tester.pump(_frame);
    expect(rig.bottomOf(4000), closeTo(phone.height - 8, _still));
  });

  testWidgets('a finger that moves a little still follows once it lifts', (
    tester,
  ) async {
    final rig = await open(tester);
    final finger = await tester.startGesture(const Offset(200, 400));
    await finger.moveBy(const Offset(0, 20));
    await tester.pump(_frame);
    await rig.replace(lines(0, 4004));
    final read = rig.readRow();
    final top = rig.topOf(read)!;
    await finger.moveBy(const Offset(0, -5));
    await tester.pump(_frame);
    expect(rig.topOf(read), closeTo(top - 5, _still));
    await finger.up();
    await tester.pumpAndSettle();
    expect(rig.bottomOf(4004), closeTo(phone.height - 8, _still));
  });

  testWidgets('an image that loads under a finger is made up for on lifting', (
    tester,
  ) async {
    final rig = await open(tester);
    final finger = await tester.startGesture(const Offset(200, 400));
    final read = rig.readRow();
    final image = rig
        .visible()
        .firstWhere((row) => row.id % 11 == 3 && row.id > read)
        .id;
    await expectStill(rig, read, () async {
      rig.imageOf(image).value += 100;
      await tester.pump();
    });
    await finger.up();
    await tester.pump(_frame);
    expect(rig.bottomOf(3999), closeTo(phone.height - 8, _still));
  });

  testWidgets('a finger that scrolls away after a removal stops following', (
    tester,
  ) async {
    final rig = await open(tester);
    final finger = await tester.startGesture(const Offset(200, 400));
    final read = rig.readRow();
    await rig.replace([
      for (final item in rig.items)
        if (item.id != read + 2) item,
    ]);
    await finger.moveBy(const Offset(0, 20));
    await finger.moveBy(const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 500));
    final top = rig.topOf(read)!;
    await finger.up();
    await tester.pumpAndSettle();
    expect(rig.controller.intent, TimelineIntent.free);
    expect(rig.topOf(read), closeTo(top, _still));
  });

  testWidgets(
    'a message during the bounce at the end is followed when it stops',
    (tester) async {
      final rig = await open(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await tester.pump(_frame);
      await tester.pump(const Duration(milliseconds: 80));
      await rig.replace(lines(0, 4010));
      await tester.pump(const Duration(milliseconds: 80));
      await rig.replace(lines(0, 4200));
      await tester.pumpAndSettle();
      expect(rig.bottomOf(4200), closeTo(phone.height - 8, _still));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('a jump to the end works while a finger rests on the text', (
    tester,
  ) async {
    final rig = await open(tester, position: const TimelinePosition(700, 0));
    final finger = await tester.startGesture(const Offset(200, 400));
    expect(await rig.controller.jumpToLatest(), isTrue);
    await tester.pump(_frame);
    expect(rig.bottomOf(3999), closeTo(phone.height - 8, _still));
    await finger.up();
  });

  testWidgets('a finger can lift after the timeline is gone', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(const Offset(200, 400));
    await tester.pumpWidget(const SizedBox());
    await finger.up();
  });

  testWidgets('messages during a fling into the end wait until it stops', (
    tester,
  ) async {
    final rig = await open(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
    await tester.pumpAndSettle();
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -100),
      800,
    );
    while (rig.controller.intent != TimelineIntent.following) {
      await tester.pump(_frame);
    }
    final read = rig.readRow();
    await expectStill(rig, read, () => rig.replace(lines(0, 4020)), frames: 1);
    await tester.pumpAndSettle();
    expect(rig.bottomOf(4020), closeTo(phone.height - 8, _still));
  });

  for (final (name, away) in [('up', 700.0), ('down', -700.0)]) {
    testWidgets('rows that changed out of sight pass under the finger, $name', (
      tester,
    ) async {
      final rig = await open(
        tester,
        position: const TimelinePosition(2000, 0.5),
      );
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(CustomScrollView), Offset(0, away));
        await tester.pumpAndSettle();
      }
      for (var id = 1900; id < 2100; id++) {
        if (id % 11 == 3) rig.imageOf(id).value = 40.0 + (id * 91) % 400;
      }
      final finger = await tester.startGesture(const Offset(200, 400));
      await finger.moveBy(Offset(0, -away.sign * 30));
      await tester.pump(_frame);
      for (var frame = 0; frame < 400; frame++) {
        final rows = rig.visible();
        final row = rows[rows.length ~/ 2];
        await finger.moveBy(Offset(0, -away.sign * 17));
        await tester.pump(_frame);
        expect(
          rig.topOf(row.id),
          closeTo(row.top - away.sign * 17, _still),
          reason: 'row ${row.id}, frame $frame',
        );
      }
      await finger.up();
    });
  }

  testWidgets('the text stays when the read item itself is removed', (
    tester,
  ) async {
    final rig = await open(tester, position: const TimelinePosition(2000, 0.2));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -60));
    await tester.pumpAndSettle();
    final read = rig.readRow();
    await expectStill(
      rig,
      read + 1,
      () => rig.replace([
        for (final item in rig.items)
          if (item.id != read) item,
      ]),
    );
  });

  testWidgets('the text stays when the read item gets a heading of its own', (
    tester,
  ) async {
    final rig = await open(tester, position: const TimelinePosition(2000, 0));
    rig.itemBuilder = (context, line) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (line.version == 1) const SizedBox(height: 40),
        rig.buildLine(context, line),
      ],
    );
    await rig.show();
    expect(rig.readRow(), 2000);
    await expectStill(
      rig,
      2001,
      () => rig.replace([
        for (final item in rig.items)
          if (item.id == 2000)
            Line(2000, item.time, version: 1)
          else if (item.id != 1999)
            item,
      ]),
    );
  });

  testWidgets(
    'a page that arrives while the finger pulls past the top moves nothing',
    (tester) async {
      final rig = await open(tester, position: const TimelinePosition(0, 0.1));
      final finger = await tester.startGesture(const Offset(200, 300));
      for (var pull = 0; pull < 12; pull++) {
        await finger.moveBy(const Offset(0, 30));
        await tester.pump(_frame);
      }
      await expectStill(rig, 1, () => rig.replace(lines(-100, 3999)));
      await finger.up();
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('the dragged text stays under the finger while items arrive', (
    tester,
  ) async {
    final rig = await open(tester, position: const TimelinePosition(2000, 0.1));
    final finger = await tester.startGesture(const Offset(200, 300));
    await finger.moveBy(const Offset(0, 30));
    await tester.pump(_frame);
    final random = Random(7);
    final read = rig.readRow();
    var expected = rig.topOf(read)!;
    for (var frame = 0; frame < 60; frame++) {
      final by = random.nextInt(21) - 9.0;
      await finger.moveBy(Offset(0, by));
      expected += by;
      if (frame.isEven) {
        final first = rig.items.first.id;
        rig.items = [...lines(first - 20, first - 1), ...rig.items];
      }
      if (frame % 3 == 0) {
        rig.items = [...rig.items, line(rig.items.last.id + 1)];
      }
      if (frame % 5 == 0) {
        rig.imageOf(1992).value += 31;
        rig.imageOf(2003).value += 17;
      }
      if (frame % 7 == 0) {
        rig.items = [
          for (final item in rig.items) ...[
            if (item.id == read - 1)
              Line(300000 + frame, timeOfLine(read - 2 + frame / 100)),
            item,
          ],
        ];
      }
      await rig.show();
      expect(rig.topOf(read), closeTo(expected, _still), reason: '$frame');
    }
    await finger.up();
    await tester.pumpAndSettle();
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final velocity in [3000.0, -3000.0]) {
      testWidgets('a fling of $velocity runs the same while the list changes', (
        tester,
      ) async {
        Future<List<Map<int, double>>> fling({required bool busy}) async {
          final rig = Rig(
            tester,
            items: lines(0, 3999),
            controller: TimelineController(
              position: const TimelinePosition(2000, 0.1),
            ),
          )..useView();
          await rig.show();
          await tester.fling(
            find.byType(CustomScrollView),
            Offset(0, velocity.sign * 200),
            velocity.abs(),
          );
          final frames = <Map<int, double>>[];
          for (var frame = 0; frame < 120; frame++) {
            if (busy && frame % 4 == 1) {
              rig.items = [
                ...lines(rig.items.first.id - 50, rig.items.first.id - 1),
                ...rig.items,
                line(rig.items.last.id + 1),
              ];
            }
            if (busy && frame % 9 == 2) {
              final shown = rig.visible();
              final passed = velocity > 0
                  ? shown.last.id + 3
                  : shown.first.id - 3;
              rig.items = [
                for (final item in rig.items)
                  if (item.id != passed) item,
              ];
            }
            await rig.show();
            await tester.pump(_frame);
            frames.add({for (final row in rig.visible()) row.id: row.top});
          }
          return frames;
        }

        final quiet = await fling(busy: false);
        final busy = await fling(busy: true);
        var compared = 0;
        for (var frame = 0; frame < quiet.length; frame++) {
          for (final MapEntry(key: id, value: top) in quiet[frame].entries) {
            if (busy[frame][id] case final other?) {
              compared++;
              expect(other, closeTo(top, 0.5), reason: '$id at $frame');
            }
          }
        }
        expect(compared, greaterThan(500));
      }, variant: TargetPlatformVariant.only(platform));
    }
  }

  testWidgets('hundreds of mixed changes never move the read item', (
    tester,
  ) async {
    final rig = await open(tester, position: const TimelinePosition(2000, 0.1));
    final random = Random(42);
    var nextId = 500000;
    for (var step = 0; step < 400; step++) {
      final read = rig.readRow();
      final before = rig.topOf(read)!;
      final items = [...rig.items];
      final at = items.indexWhere((item) => item.id == read);
      final change = random.nextInt(7);
      switch (change) {
        case 0:
          final first = items.first.time;
          items.insertAll(0, [
            for (var i = 30; i > 0; i--)
              Line(nextId++, first.subtract(Duration(minutes: i * 40))),
          ]);
        case 1:
          final last = items.last.time;
          items.add(Line(nextId++, last.add(const Duration(minutes: 40))));
        case 2:
          final to = at - 15 + random.nextInt(30);
          items.insert(to, Line(nextId++, items[to].time));
        case 3:
          final from = at - 15 + random.nextInt(30);
          if (from != at) items.removeAt(from);
        case 4:
          final from = at - 6 + random.nextInt(12);
          if (from != at) {
            final old = items[from];
            items[from] = Line(old.id, old.time, version: old.version ^ 1);
          }
        case 5:
          for (final row in rig.visible()) {
            if (row.id % 11 == 3 && row.id != read) {
              rig.imageOf(row.id).value = 40.0 + random.nextInt(300);
            }
          }
        case 6:
          rig.keyboard = random.nextBool() ? 0 : 300;
      }
      await rig.replace(items);
      expect(
        rig.topOf(read),
        closeTo(before, _still),
        reason: 'step $step, change $change',
      );
      if (step % 10 == 9) {
        await tester.drag(
          find.byType(CustomScrollView),
          Offset(0, random.nextInt(1200) - 600.0),
        );
        await tester.pumpAndSettle();
      }
    }
  });
}
