import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_skeleton.dart';

import 'timeline_rig.dart';

const _still = 0.01;
const _frame = Duration(milliseconds: 16);

void main() {
  Future<Rig> open(
    WidgetTester tester, {
    List<Line>? items,
    TimelinePosition position = const TimelinePosition.latest(),
    void Function(Rig rig)? configure,
  }) async {
    final rig = Rig(
      tester,
      items: items ?? lines(0, 3999),
      controller: TimelineController(position: position),
    )..useView();
    configure?.call(rig);
    await rig.show();
    return rig;
  }

  testWidgets('a timeline opens at the newest item in its first frame', (
    tester,
  ) async {
    final rig = await open(tester);
    expect(rig.bottomOf(3999), closeTo(phone.height - 8, _still));
    expect(rig.counters.builds, lessThan(60));
  });

  testWidgets('a few items sit at the bottom', (tester) async {
    final rig = await open(tester, items: lines(0, 2));
    expect(rig.bottomOf(2), closeTo(phone.height - 8, _still));
    await rig.replace(lines(0, 3));
    expect(rig.bottomOf(3), closeTo(phone.height - 8, _still));
  });

  testWidgets('the first item of an empty timeline lands at the bottom', (
    tester,
  ) async {
    final rig = await open(tester, items: []);
    await rig.replace(lines(0, 0));
    expect(rig.bottomOf(0), closeTo(phone.height - 8, _still));
    await rig.replace([]);
    await rig.replace(lines(5, 90));
    expect(rig.bottomOf(90), closeTo(phone.height - 8, _still));
  });

  testWidgets('a saved position comes back after a restart', (tester) async {
    final rig = await open(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 5321));
    await tester.pumpAndSettle();
    final saved = rig.controller.position;
    final before = rig.visible();
    await tester.pumpWidget(const SizedBox());

    final again = await open(tester, position: saved);
    expect(again.visible().length, before.length);
    for (final (index, row) in again.visible().indexed) {
      expect(row.id, before[index].id);
      expect(row.top, closeTo(before[index].top, _still));
    }
  });

  testWidgets('a controller keeps the place while its timeline is away', (
    tester,
  ) async {
    final rig = await open(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    final read = rig.readRow();
    final before = rig.topOf(read)!;
    await tester.pumpWidget(const SizedBox());
    rig.items = lines(-50, 4020);
    await rig.show();
    expect(rig.topOf(read), closeTo(before, _still));
  });

  testWidgets('a jump puts the item at the asked height in one frame', (
    tester,
  ) async {
    final rig = await open(tester);
    rig.counters.builds = 0;
    final jumped = rig.controller.jumpTo(700, alignment: 0.5);
    await tester.pump();
    expect(await jumped, isTrue);
    expect(rig.topOf(700), closeTo(400, _still));
    expect(rig.counters.builds, lessThan(80));
    expect(rig.controller.intent, TimelineIntent.holding);
  });

  testWidgets('a jump near the end stops at the end and then holds', (
    tester,
  ) async {
    final rig = await open(tester);
    await rig.controller.jumpTo(3998, alignment: 0);
    await tester.pump();
    final top = rig.topOf(3998)!;
    expect(rig.bottomOf(3999), closeTo(phone.height - 8, _still));
    await rig.replace(lines(0, 4003));
    expect(rig.topOf(3998), closeTo(top, _still));
    expect(rig.controller.intent, TimelineIntent.holding);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a drag right after a jump starts from the new place', (
      tester,
    ) async {
      final rig = await open(tester);
      await rig.controller.jumpTo(700, alignment: 0.5);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(rig.topOf(700), inInclusiveRange(330, 400));
      expect(rig.controller.intent, TimelineIntent.free);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('a jump back to the latest item follows again', (tester) async {
    final rig = await open(tester);
    await rig.controller.jumpTo(700);
    await tester.pump();
    await rig.controller.jumpToLatest();
    await tester.pump();
    expect(rig.controller.intent, TimelineIntent.following);
    await rig.replace(lines(0, 4001));
    expect(rig.bottomOf(4001), closeTo(phone.height - 8, _still));
  });

  testWidgets('a jump to an unknown item asks the host for it', (tester) async {
    final asked = <Object>[];
    final rig = await open(
      tester,
      items: lines(3000, 3999),
      configure: (rig) => rig.loadAround = (target) async {
        asked.add((target as TimelineItemTarget).id);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return () => rig.give(lines(80, 180));
      },
    );
    final before = rig.visible();
    final jumped = rig.controller.jumpTo(120);
    await tester.pump(const Duration(milliseconds: 100));
    expect(rig.visible(), before);
    await tester.pump(const Duration(milliseconds: 300));
    expect(await jumped, isTrue);
    expect(asked, [120]);
    expect(rig.topOf(120), closeTo(200, _still));
  });

  testWidgets('a jump the host cannot do leaves the text alone', (
    tester,
  ) async {
    final rig = await open(
      tester,
      configure: (rig) => rig.loadAround = (_) async => null,
    );
    final before = rig.visible();
    expect(await rig.controller.jumpTo('gone'), isFalse);
    await tester.pump();
    expect(rig.visible(), before);
  });

  testWidgets('scrolling away gives up a jump that is still loading', (
    tester,
  ) async {
    final found = Completer<VoidCallback?>();
    final rig = await open(
      tester,
      configure: (rig) => rig.loadAround = (_) => found.future,
    );
    final jumped = rig.controller.jumpTo(-20);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await tester.pumpAndSettle();
    final read = rig.readRow();
    final before = rig.topOf(read)!;
    await rig.replace(lines(-40, 3999));
    found.complete(() => rig.give(lines(-60, 60)));
    expect(await jumped, isFalse);
    await tester.pump();
    expect(rig.topOf(read), closeTo(before, _still));
  });

  testWidgets('a jump the host answers without the item is over', (
    tester,
  ) async {
    final rig = await open(
      tester,
      configure: (rig) => rig.loadAround = (_) async => () {},
    );
    final jumped = rig.controller.jumpTo(-20);
    await tester.pump();
    expect(await jumped, isFalse);
    await rig.replace(lines(-40, 3999));
    expect(rig.controller.intent, TimelineIntent.following);
  });

  testWidgets('a saved place that cannot be loaded gives way to the items', (
    tester,
  ) async {
    var asked = 0;
    final errors = await uncaughtIn(() async {
      await open(
        tester,
        items: lines(0, 3),
        position: const TimelinePosition(-5, 0),
        configure: (rig) => rig
          ..loadAround = ((_) async => throw const FormatException('broken'))
          ..loadOlder = () {
            asked++;
            return Completer<bool>().future;
          },
      );
      expect(find.byType(TimelineSkeleton), findsOneWidget);
      await tester.pump(_frame);
      await tester.pump(_frame);
    });
    expect(errors, [isFormatException]);
    expect(find.byType(TimelineSkeleton), findsNothing);
    expect(asked, 1);
  });

  testWidgets('a jump shows its text while the saved place still loads', (
    tester,
  ) async {
    final rig = await open(
      tester,
      position: const TimelinePosition(-5, 0),
      configure: (rig) =>
          rig.loadAround = (_) => Completer<VoidCallback?>().future,
    );
    expect(await rig.controller.jumpToLatest(), isTrue);
    await tester.pump();
    expect(find.byType(TimelineSkeleton), findsNothing);
  });

  testWidgets('another chat opens at its own place', (tester) async {
    final rig = await open(tester);
    await rig.controller.jumpTo(700);
    await tester.pump();
    final left = rig.controller;
    rig
      ..controller = TimelineController(
        position: const TimelinePosition(1200, 0.5),
      )
      ..items = lines(1000, 1500);
    await rig.show();
    expect(rig.topOf(1200), closeTo(400, _still));
    expect(left.position, const TimelinePosition(700, 0.25));
  });

  testWidgets('no room for the text keeps the held place', (tester) async {
    final rig = await open(tester, position: const TimelinePosition(2004, 0));
    rig.keyboard = phone.height;
    await rig.show();
    expect(rig.controller.position.id, 2004);
    rig.keyboard = 0;
    await rig.show();
    expect(rig.topOf(2004), closeTo(0, _still));
  });

  testWidgets('a jump to a day finds its first item', (tester) async {
    final rig = await open(tester);
    final day = DateTime(2026, 5, 20);
    expect(await rig.controller.jumpToTime(day), isTrue);
    await tester.pump();
    final first = rig.items.firstWhere((line) => !line.time.isBefore(day));
    expect(rig.topOf(first.id), closeTo(800 * 0.12, _still));
  });

  testWidgets('a window that is not at the present never follows its end', (
    tester,
  ) async {
    final rig = await open(
      tester,
      position: const TimelinePosition(120, 0.2),
      items: lines(80, 180),
      configure: (rig) => rig.loadNewer = () => Completer<bool>().future,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -20000));
    await tester.pump(const Duration(seconds: 1));
    expect(rig.controller.intent, TimelineIntent.free);
    final top = rig.topOf(180)!;
    await rig.replace(lines(80, 280));
    expect(rig.topOf(180), closeTo(top, _still));
  });

  group('a turned phone', () {
    Future<void> turn(Rig rig) async {
      rig
        ..size = rig.size.flipped
        ..useView();
      await rig.show();
    }

    testWidgets('keeps the newest item at the bottom', (tester) async {
      final rig = await open(tester);
      await turn(rig);
      expect(rig.bottomOf(3999), closeTo(400 - 8, _still));
      await turn(rig);
      expect(rig.bottomOf(3999), closeTo(800 - 8, _still));
    });

    testWidgets('keeps a held item at its height', (tester) async {
      final rig = await open(tester);
      await rig.controller.jumpTo(700, alignment: 0.4);
      await tester.pump();
      await turn(rig);
      expect(rig.topOf(700), closeTo(0.4 * 400, _still));
      await turn(rig);
      expect(rig.topOf(700), closeTo(0.4 * 800, _still));
    });

    testWidgets('keeps the read item where it is', (tester) async {
      final rig = await open(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      final read = rig.readRow();
      final before = rig.topOf(read)!;
      await turn(rig);
      expect(rig.topOf(read), closeTo(before, _still));
      await turn(rig);
      expect(rig.topOf(read), closeTo(before, _still));
    });

    testWidgets('keeps the read part of a text taller than the screen', (
      tester,
    ) async {
      final rig = await open(
        tester,
        items: lines(0, 100),
        position: const TimelinePosition(50, -1.5),
        configure: (rig) => rig.itemBuilder = (context, line) => Text(
          key: ValueKey(line.id),
          'word ' * (line.id == 50 ? 1500 : 3),
          style: const TextStyle(fontSize: 16, height: 1.25),
        ),
      );
      double readShare() =>
          -rig.topOf(50)! / tester.getSize(rig.row(50)).height;
      final before = readShare();
      await turn(rig);
      expect(readShare(), closeTo(before, 0.001));
      await turn(rig);
      expect(readShare(), closeTo(before, 0.001));
    });
  });

  testWidgets('the keyboard pushes up a held item it would cover', (
    tester,
  ) async {
    final rig = await open(tester);
    await rig.controller.jumpTo(704, alignment: 0.8);
    await tester.pump();
    rig.keyboard = 320;
    await rig.show();
    expect(rig.bottomOf(704), closeTo(480, _still));
    expect(rig.controller.intent, TimelineIntent.holding);
  });

  testWidgets('text left just above the end stays until the next message', (
    tester,
  ) async {
    final rig = await open(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 20));
    await tester.pump();
    final top = rig.topOf(3999)!;
    expect(rig.bottomOf(3999), closeTo(phone.height + 12, _still));
    await tester.pumpAndSettle();
    await rig.show();
    expect(rig.topOf(3999), closeTo(top, _still));
    expect(rig.controller.intent, TimelineIntent.following);
    await rig.replace(lines(0, 4000));
    expect(rig.bottomOf(4000), closeTo(phone.height - 8, _still));
  });

  testWidgets('a drag up stops following', (tester) async {
    final rig = await open(tester);
    final finger = await tester.startGesture(const Offset(200, 400));
    await finger.moveBy(const Offset(0, 60));
    await tester.pump();
    await tester.pump();
    expect(rig.controller.intent, TimelineIntent.free);
    final top = rig.topOf(3998)!;
    await rig.replace(lines(0, 4001));
    expect(rig.topOf(3998), closeTo(top, _still));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a whole new list keeps the time that was read', (tester) async {
    final rig = await open(tester, position: const TimelinePosition(2000, 0.1));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 60));
    await tester.pumpAndSettle();
    final read = rig.readRow();
    final before = rig.topOf(read)!;
    await rig.replace([
      for (var id = 0; id < 4000; id++) Line(id + 1000000, timeOfLine(id)),
    ]);
    expect(rig.topOf(read + 1000000), closeTo(before, _still));
  });

  testWidgets('a list that gets shorter leaves no gap under its end', (
    tester,
  ) async {
    final rig = await open(tester, position: const TimelinePosition(3980, 0));
    await rig.replace(lines(0, 3982));
    expect(rig.bottomOf(3982), closeTo(phone.height - 8, _still));
  }, variant: TargetPlatformVariant.mobile());
}
