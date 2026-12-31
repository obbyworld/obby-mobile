import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/timeline/timeline.dart';
import 'package:obby_mobile/ui/timeline/timeline_labels.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';
import 'package:obby_mobile/ui/timeline/timeline_scrubber.dart';
import 'package:obby_mobile/ui/timeline/timeline_skeleton.dart';

import 'timeline_rig.dart';

const _still = 0.01;
const _frame = Duration(milliseconds: 16);

final Finder _thumb = find.byKey(TimelineScrubber.thumbKey);
final Finder _date = find.byKey(TimelineScrubber.dateKey);

/// One stretch for each day, weighted with its number of lines.
TimelineRange rangeOf(List<Line> lines) {
  final days = <DateTime, List<Line>>{};
  for (final line in lines) {
    (days[DateUtils.dateOnly(line.time)] ??= []).add(line);
  }
  return TimelineRange([
    for (final day in days.values)
      (start: day.first.time, end: day.last.time, weight: day.length),
  ]);
}

void main() {
  Future<Rig> open(
    WidgetTester tester, {
    int first = 0,
    int last = 3999,
    TimelineRange? range,
    void Function(Rig rig)? configure,
  }) async {
    final rig = Rig(tester, items: lines(first, last))
      ..range = range ?? rangeOf(lines(first, last))
      ..useView();
    configure?.call(rig);
    await rig.show();
    return rig;
  }

  double thumbTop(WidgetTester tester) => tester.getTopLeft(_thumb).dy;

  /// Scrolls a little, which brings up the thumb.
  Future<void> wake(WidgetTester tester, {double by = 100}) async {
    await tester.drag(find.byType(CustomScrollView), Offset(0, by));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('the thumb shows while scrolling and leaves afterwards', (
    tester,
  ) async {
    await open(tester);
    expect(_thumb.hitTestable(), findsNothing);
    await wake(tester);
    expect(_thumb.hitTestable(), findsOneWidget);
    expect(_date, findsNothing);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(_thumb.hitTestable(), findsNothing);
  });

  for (final direction in TextDirection.values) {
    testWidgets('the thumb stays under the finger, ${direction.name}', (
      tester,
    ) async {
      final rig = await open(
        tester,
        configure: (rig) => rig.direction = direction,
      );
      await wake(tester);
      expect(
        tester.getTopLeft(_thumb).dx,
        direction == TextDirection.ltr ? phone.width - 48 : 0,
      );
      final grabbed = tester.getCenter(_thumb) + const Offset(3, 9);
      final finger = await tester.startGesture(grabbed);
      var at = grabbed.dy;
      var worst = 0.0;
      final offset = at - thumbTop(tester);
      for (var frame = 0; frame < 160; frame++) {
        final by = frame < 80 ? -8.0 : (frame.isEven ? 7.0 : -3.0);
        await finger.moveBy(Offset(0, by));
        at += by;
        await tester.pump(_frame);
        final expected = (at - offset).clamp(0, phone.height - 48);
        final gap = (thumbTop(tester) - expected).abs();
        if (gap > worst) worst = gap;
        expect(tester.getSize(_thumb), const Size(48, 48));
      }
      expect(worst, lessThan(0.001));

      final released = thumbTop(tester);
      await finger.up();
      await tester.pump();
      expect(thumbTop(tester), closeTo(released, 1));
      expect(rig.controller.intent, TimelineIntent.free);
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });
  }

  testWidgets('each place on the track shows the history of that place', (
    tester,
  ) async {
    final rig = await open(tester);
    await wake(tester);
    final finger = await tester.startGesture(tester.getCenter(_thumb));
    final range = rangeOf(rig.items);
    for (final fraction in [0.9, 0.5, 0.25, 0.75, 0.1]) {
      final center = 24 + fraction * (phone.height - 48);
      await finger.moveTo(Offset(phone.width - 24, center));
      await tester.pump(_frame);
      final shown = [
        for (final row in rig.visible())
          range.fractionOf(timeOfLine(row.id).microsecondsSinceEpoch),
      ];
      expect(shown.first, lessThanOrEqualTo(fraction + 0.001));
      expect(shown.last, greaterThanOrEqualTo(fraction - 0.001));
    }
    await finger.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('the ends of the track are the first and the newest item', (
    tester,
  ) async {
    final rig = await open(tester);
    await wake(tester);
    final finger = await tester.startGesture(tester.getCenter(_thumb));
    await finger.moveBy(const Offset(0, -900));
    await tester.pump(_frame);
    expect(rig.topOf(0), isNotNull);
    expect(rig.visible().first.id, 0);
    await finger.moveBy(const Offset(0, 1000));
    await tester.pump(_frame);
    expect(rig.bottomOf(3999), closeTo(phone.height - 8, _still));
    await finger.up();
    await tester.pump();
    await rig.replace(lines(0, 4000));
    expect(rig.controller.intent, TimelineIntent.following);
    expect(rig.bottomOf(4000), closeTo(phone.height - 8, _still));
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a pause on screen leaves the thumb at the end and where the '
      'finger lets go', (tester) async {
    final items = [
      for (var id = 0; id < 43; id++)
        Line(id, start.add(Duration(minutes: id, hours: id < 40 ? 0 : 5))),
    ];
    final rig = Rig(tester, items: items)
      ..range = rangeOf(items)
      ..useView();
    await rig.show();
    await wake(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pump();
    expect(rig.controller.intent, TimelineIntent.following);
    expect(tester.getBottomLeft(_thumb).dy, closeTo(phone.height, _still));
    final finger = await tester.startGesture(tester.getCenter(_thumb));
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(0, -60));
      await tester.pump(_frame);
      await tester.pump(_frame);
      final held = thumbTop(tester);
      await finger.up();
      await tester.pump(_frame);
      await tester.pump(_frame);
      expect(thumbTop(tester), closeTo(held, _still));
      await finger.down(tester.getCenter(_thumb));
    }
    await finger.up();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 9000));
    await tester.pump();
    expect(thumbTop(tester), closeTo(0, _still));
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  for (final (name, direction) in [('up', 1.0), ('down', -1.0)]) {
    testWidgets('scrolling $name never moves the thumb the other way', (
      tester,
    ) async {
      final rig = await open(tester);
      await rig.controller.jumpTo(2000);
      await wake(tester, by: 40 * direction);
      final finger = await tester.startGesture(const Offset(200, 400));
      await finger.moveBy(Offset(0, 20 * direction));
      await tester.pump(_frame);
      final started = thumbTop(tester);
      var before = started;
      for (var frame = 0; frame < 400; frame++) {
        await finger.moveBy(Offset(0, 90 * direction));
        await tester.pump(_frame);
        final now = thumbTop(tester);
        expect((before - now) * direction, greaterThanOrEqualTo(-1e-6));
        before = now;
      }
      expect((started - before) * direction, greaterThan(50));
      await finger.up();
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });
  }

  testWidgets('loading history leaves the thumb where it is', (tester) async {
    final range = rangeOf(lines(-3000, 3999));
    final rig = await open(tester, range: range);
    await wake(tester, by: 700);
    final before = thumbTop(tester);
    for (var page = 1; page <= 20; page++) {
      await rig.replace(lines(-page * 100, 3999));
      await tester.pump(_frame);
      expect(thumbTop(tester), before, reason: 'page $page');
    }
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a longer known history waits until the thumb is hidden', (
    tester,
  ) async {
    final rig = await open(tester);
    await wake(tester, by: 3000);
    final before = thumbTop(tester);
    rig.range = rangeOf(lines(-8000, 3999));
    await rig.show();
    expect(thumbTop(tester), before);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    await wake(tester);
    expect(thumbTop(tester), greaterThan(before));
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('new items during a drag leave the thumb and the range', (
    tester,
  ) async {
    final rig = await open(tester);
    await wake(tester);
    final finger = await tester.startGesture(tester.getCenter(_thumb));
    await finger.moveBy(const Offset(0, -300));
    await tester.pump(_frame);
    final thumb = thumbTop(tester);
    final read = rig.readRow();
    final before = rig.topOf(read)!;
    rig.range = rangeOf(lines(-500, 4500));
    await rig.replace(lines(-500, 4500));
    expect(thumbTop(tester), thumb);
    expect(rig.topOf(read), closeTo(before, _still));
    await finger.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('history that is not loaded shows placeholders until it is', (
    tester,
  ) async {
    final asked = <DateTime>[];
    final answer = Completer<VoidCallback?>();
    final rig = await open(
      tester,
      first: 3500,
      range: rangeOf(lines(0, 3999)),
      configure: (rig) => rig
        ..loadOlder = null
        ..loadNewer = null
        ..loadAround = (target) {
          asked.add((target as TimelineTimeTarget).time);
          return answer.future;
        },
    );
    rig.loadOlder = () => Completer<Never>().future;
    await rig.show();
    await wake(tester);
    final finger = await tester.startGesture(tester.getCenter(_thumb));
    await finger.moveBy(const Offset(0, -300));
    await tester.pump(_frame);
    await finger.moveBy(const Offset(0, -80));
    await tester.pump(_frame);
    final thumb = thumbTop(tester);
    expect(find.byType(TimelineSkeleton), findsOneWidget);
    expect(asked, isEmpty);
    await tester.pump(const Duration(milliseconds: 160));
    expect(asked, hasLength(1));

    await finger.up();
    await tester.pump(_frame);
    expect(thumbTop(tester), thumb);
    expect(find.byType(TimelineSkeleton), findsOneWidget);
    final id = asked.single.difference(start).inMinutes ~/ 97;
    answer.complete(() => rig.give(lines(id - 60, id + 60)));
    await tester.pump(_frame);
    await tester.pump(_frame);
    expect(find.byType(TimelineSkeleton), findsNothing);
    expect(rig.visible().map((row) => row.id), contains(id));
    expect(asked, hasLength(1));
  });

  for (final (name, answer) in <(String, TimelineTargetLoader)>[
    ('is not found', (_) async => null),
    ('fails', (_) async => throw const FormatException('broken')),
  ]) {
    testWidgets('history that $name gives the old place back', (tester) async {
      final errors = await uncaughtIn(() async {
        final rig = await open(
          tester,
          first: 3500,
          range: rangeOf(lines(0, 3999)),
          configure: (rig) => rig
            ..loadOlder = (() => Completer<Never>().future)
            ..loadAround = answer,
        );
        await wake(tester);
        final before = rig.visible();
        final finger = await tester.startGesture(tester.getCenter(_thumb));
        await finger.moveBy(const Offset(0, -400));
        await tester.pump(_frame);
        expect(find.byType(TimelineSkeleton), findsOneWidget);
        await finger.up();
        await tester.pump(_frame);
        await tester.pump(_frame);
        expect(find.byType(TimelineSkeleton), findsNothing);
        expect(rig.visible(), before);
        await tester.pumpAndSettle(const Duration(seconds: 2));
      });
      expect(errors, name == 'fails' ? [isFormatException] : isEmpty);
    });
  }

  testWidgets('a drag ticks once for each month it crosses', (tester) async {
    final ticks = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') ticks.add(call.arguments);
        return null;
      },
    );
    final rig = await open(tester);
    await wake(tester);
    ticks.clear();
    final finger = await tester.startGesture(tester.getCenter(_thumb));
    for (var frame = 0; frame < 800; frame++) {
      await finger.moveBy(const Offset(0, -1));
      await tester.pump(_frame);
    }
    final months = {for (final line in rig.items) line.time.month};
    expect(ticks, hasLength(months.length - 1));
    expect(ticks.toSet(), {'HapticFeedbackType.selectionClick'});
    await finger.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('the date opens a picker that goes to the picked day', (
    tester,
  ) async {
    final rig = await open(tester);
    await wake(tester);
    await tester.tap(_thumb);
    await tester.pump();
    await tester.tap(_date);
    await tester.pumpAndSettle();
    await tester.tap(find.text('12'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final last = rig.items.last.time;
    final day = DateTime(last.year, last.month, 12);
    final first = rig.items.firstWhere((line) => !line.time.isBefore(day));
    expect(rig.topOf(first.id), closeTo(800 * 0.12, _still));
  });

  testWidgets('the date takes the place of the jump buttons and of the day at '
      'the top', (tester) async {
    final rig = await open(
      tester,
      configure: (rig) => rig.jumpButtons = const Text('jump'),
    );
    await wake(tester);
    expect(find.text('jump'), findsOneWidget);
    double dayAtTop() => tester
        .widget<TimelineLabels>(find.byType(TimelineLabels))
        .stuckOpacity
        .value;
    expect(dayAtTop(), 1);
    final finger = await tester.startGesture(tester.getCenter(_thumb));
    await finger.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(_date.hitTestable(), findsOneWidget);
    expect(find.text('jump'), findsNothing);
    expect(dayAtTop(), 0);
    await finger.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(_date, findsNothing);
    expect(find.text('jump'), findsOneWidget);
    expect(rig.controller.intent, TimelineIntent.free);
  });

  testWidgets('a screen reader finds the thumb and can move it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await open(tester, configure: (rig) => rig.accessible = true);
    await tester.pump();
    expect(
      find.semantics.byLabel('Date').evaluate().single,
      isSemantics(isSlider: true, hasDecreaseAction: true),
    );
    final before = rig.visible().first.id;
    tester.semantics.decrease(find.semantics.byLabel('Date'));
    await tester.pump();
    expect(before - rig.visible().first.id, closeTo(200, 40));
    semantics.dispose();
  });

  testWidgets('a screen reader hears the date of a history that grew', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await open(tester, configure: (rig) => rig.accessible = true);
    rig.range = rangeOf(lines(0, 5999));
    await rig.replace(lines(0, 5999));
    await tester.pump();
    await tester.pump();
    expect(
      find.semantics.byLabel('Date').evaluate().single.value,
      DateFormat.yMMMd('en').format(timeOfLine(5999)),
    );
    semantics.dispose();
  });

  testWidgets('without a known history there is no thumb', (tester) async {
    final rig = Rig(tester, items: lines(0, 99))..useView();
    await rig.show();
    await wake(tester);
    expect(_thumb, findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });
}
