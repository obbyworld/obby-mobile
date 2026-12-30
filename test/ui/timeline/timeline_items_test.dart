import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_jump_buttons.dart';
import 'package:obby_mobile/ui/timeline/timeline_labels.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';

import 'timeline_rig.dart';

const _still = 0.01;
const _frame = Duration(milliseconds: 16);

Finder _label(String text) =>
    find.descendant(of: find.byType(TimelineLabels), matching: find.text(text));

/// The day labels from top to bottom. A label that is not painted has no place,
/// so it reports the corner of the screen.
List<Rect> _paintedDays(WidgetTester tester) => [
  for (final element
      in find
          .descendant(
            of: find.byType(TimelineLabels),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is ShapeDecoration,
            ),
          )
          .evaluate())
    if (tester.getRect(find.byWidget(element.widget)) case final rect)
      if (rect.left > 0) rect,
]..sort((a, b) => a.top.compareTo(b.top));

String _nameOf(DateTime day) => DateFormat.yMMMMEEEEd('en').format(day);

void main() {
  Future<Rig> open(
    WidgetTester tester, {
    TimelinePosition position = const TimelinePosition(2000, 0.1),
    void Function(Rig rig)? configure,
  }) async {
    final rig = Rig(
      tester,
      items: lines(0, 3999),
      controller: TimelineController(position: position),
    )..useView();
    configure?.call(rig);
    await rig.show();
    await tester.pump();
    return rig;
  }

  group('a day', () {
    testWidgets('is named between its first item and the one above', (
      tester,
    ) async {
      final rig = await open(tester);
      final day = DateTime(2026, 5, 20);
      await rig.controller.jumpToTime(day, alignment: 0.5);
      await tester.pump();
      await tester.pump();
      final first = rig.items.firstWhere((line) => !line.time.isBefore(day)).id;
      final label = tester.getRect(_label(_nameOf(day)));
      expect(label.top, greaterThan(rig.bottomOf(first - 1)));
      expect(label.bottom, lessThan(rig.topOf(first)!));
    });

    testWidgets('sticks to the top and is pushed out by the next one', (
      tester,
    ) async {
      final rig = await open(tester);
      final finger = await tester.startGesture(const Offset(200, 400));
      await finger.moveBy(const Offset(0, 20));
      await tester.pump(_frame);
      await tester.pump(const Duration(milliseconds: 200));
      var pushed = 0;
      var mostAtOnce = 0;
      for (var frame = 0; frame < 400; frame++) {
        await finger.moveBy(const Offset(0, -9));
        await tester.pump(_frame);
        final labels = _paintedDays(tester);
        mostAtOnce = max(mostAtOnce, labels.length);
        for (var i = 1; i < labels.length; i++) {
          expect(labels[i].top, greaterThanOrEqualTo(labels[i - 1].bottom));
        }
        final day = DateUtils.dateOnly(timeOfLine(rig.visible().first.id));
        final top = tester.getTopLeft(_label(_nameOf(day))).dy;
        expect(top, lessThanOrEqualTo(13));
        if (top < 11) pushed++;
      }
      expect(pushed, greaterThan(0));
      expect(mostAtOnce, greaterThan(1));
      await finger.up();
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });

    testWidgets('of now is called today', (tester) async {
      final now = DateTime.now();
      final rig = Rig(tester, items: [Line(1, now)])..useView();
      await rig.show();
      expect(_label('Today'), findsOneWidget);
    });
  });

  group('the line above what is new', () {
    testWidgets('comes, moves on and goes without moving a row', (
      tester,
    ) async {
      final rig = await open(tester);
      final before = rig.visible();
      final read = before[2].id;
      for (final unread in [read, read + 1, read - 1, null]) {
        rig.unreadId = unread;
        await rig.show();
        expect(rig.visible(), before);
        final labels = find.descendant(
          of: find.byType(TimelineLabels),
          matching: find.byType(Flow),
        );
        final danger = ObbyColors.of(tester.element(labels)).danger;
        if (unread == null) {
          expect(labels, isNot(paints..rrect(color: danger)));
        } else {
          expect(labels, paints..rrect(color: danger));
          expect(
            tester.getCenter(_label('New')).dy,
            closeTo(rig.topOf(unread)!, 1),
          );
        }
      }
    });
  });

  group('a row', () {
    testWidgets('keeps its state while the list changes around it', (
      tester,
    ) async {
      final rig = await open(tester);
      LineBodyState stateOf(int id) => tester.state<LineBodyState>(rig.row(id));
      final shown = [for (final row in rig.visible()) row.id];
      for (final id in shown) {
        stateOf(id).taps = id;
      }
      await rig.replace([...lines(-100, -1), ...rig.items]);
      final middle = shown[2];
      await rig.replace([
        for (final item in rig.items) ...[
          item,
          if (item.id == middle) Line(900000, item.time),
        ],
      ]);
      await rig.controller.jumpTo(shown.last, alignment: 0.6);
      await tester.pump();
      for (final row in rig.visible()) {
        if (shown.contains(row.id)) expect(stateOf(row.id).taps, row.id);
      }
      expect(stateOf(shown.last).taps, shown.last);
    });

    testWidgets('is the only one built when it changes', (tester) async {
      final rig = await open(tester);
      final read = rig.readRow();
      rig.counters.builds = 0;
      await rig.replace([
        for (final item in rig.items)
          if (item.id == read) line(read, version: 1) else item,
      ]);
      expect(rig.counters.builds, 1);
    });

    testWidgets('is not built again when a page arrives', (tester) async {
      final rig = await open(tester);
      rig.counters.builds = 0;
      await rig.replace([...lines(-100, -1), ...rig.items]);
      expect(rig.counters.builds, 0);
    });

    testWidgets('is the only one built when it arrives at the bottom', (
      tester,
    ) async {
      final rig = await open(tester, position: const TimelinePosition.latest());
      rig.counters
        ..builds = 0
        ..layouts = 0;
      await rig.replace([...rig.items, line(4000)]);
      expect(rig.counters.builds, 1);
      expect(rig.counters.layouts, 1);
    });
  });

  group('a screen reader', () {
    testWidgets('reads the rows from top to bottom across the split', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final rig = await open(
        tester,
        position: const TimelinePosition(2000, 0.5),
      );
      final read = [
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          if (RegExp(r'^line (\d+) ').firstMatch(node.label) case final match?)
            int.parse(match[1]!),
      ];
      expect(read, isNotEmpty);
      expect(read, [...read]..sort());
      expect(read.first, lessThan(2000));
      expect(read.last, greaterThan(2000));
      expect(rig.topOf(2000), closeTo(400, _still));
      semantics.dispose();
    });

    testWidgets('hears where the new items start', (tester) async {
      final semantics = tester.ensureSemantics();
      final rig = await open(tester);
      final unread = rig.visible().firstWhere((row) => row.id % 11 == 1).id;
      rig.unreadId = unread;
      await rig.show();
      expect(
        find.semantics.byLabel(RegExp('^New\nline $unread ')).evaluate(),
        hasLength(1),
      );
      expect(find.semantics.byLabel(RegExp('^New')).evaluate(), hasLength(1));
      semantics.dispose();
    });

    testWidgets('finds each day as a heading', (tester) async {
      final semantics = tester.ensureSemantics();
      final rig = await open(tester);
      await rig.controller.jumpToTime(DateTime(2026, 5, 20), alignment: 0.5);
      await tester.pump();
      expect(
        find.semantics
            .byLabel(_nameOf(DateTime(2026, 5, 20)))
            .evaluate()
            .single,
        isSemantics(isHeader: true),
      );
      semantics.dispose();
    });

    testWidgets('stays on its row while older items load', (tester) async {
      final semantics = tester.ensureSemantics();
      final rig = await open(tester);
      final read = rig.visible().firstWhere((row) => row.id % 11 == 1).id;
      final node = find.semantics.byLabel(RegExp('^line $read '));
      final before = node.evaluate().single.id;
      await rig.replace([...lines(-100, -1), ...rig.items]);
      expect(node.evaluate().single.id, before);
      semantics.dispose();
    });
  });

  testWidgets('a focused button in a row keeps the focus', (tester) async {
    final rig = await open(
      tester,
      configure: (rig) => rig.itemBuilder = (_, line) => TextButton(
        key: ValueKey(line.id),
        onPressed: () {},
        child: Text('line ${line.id}'),
      ),
    );
    const read = 2003;
    final focus = Focus.of(tester.element(find.text('line $read')))
      ..requestFocus();
    await tester.pump();
    expect(focus.hasPrimaryFocus, isTrue);
    await rig.replace([...lines(-100, -1), ...rig.items]);
    expect(focus.hasPrimaryFocus, isTrue);
    await rig.replace([
      for (final item in rig.items) ...[
        if (item.id == read) Line(900000, item.time),
        item,
      ],
    ]);
    await tester.pump();
    expect(focus.hasPrimaryFocus, isTrue);
  });

  group('the jump buttons', () {
    testWidgets('show only while the newest item is out of reach', (
      tester,
    ) async {
      late final Rig rig;
      rig = await open(
        tester,
        position: const TimelinePosition.latest(),
        configure: (rig) => rig.jumpButtons = TimelineJumpButtons(
          unread: 3,
          onLatest: () => rig.controller.jumpToLatest(),
        ),
      );
      final button = find.byTooltip('Scroll to bottom');
      expect(button, findsNothing);
      await rig.controller.jumpTo(100);
      await tester.pump();
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      await tester.pump();
      expect(rig.bottomOf(3999), closeTo(phone.height - 8, _still));
      expect(button, findsNothing);
    });

    testWidgets('go to the next mention', (tester) async {
      var asked = 0;
      final rig = await open(
        tester,
        configure: (rig) => rig.jumpButtons = TimelineJumpButtons(
          mentions: 2,
          onNextMention: () => asked++,
          onLatest: () {},
        ),
      );
      expect(rig.controller.intent, TimelineIntent.holding);
      await tester.tap(find.byTooltip('Next mention'));
      expect(asked, 1);
    });
  });

  for (final direction in TextDirection.values) {
    testWidgets('all controls fit a small screen with large text, '
        '${direction.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      final rig = await open(
        tester,
        configure: (rig) => rig
          ..size = const Size(320, 480)
          ..textScale = 2
          ..accessible = true
          ..direction = direction
          ..range = TimelineRange.between(timeOfLine(0), timeOfLine(3999))
          ..loadOlder = (() async => false)
          ..unreadId = 1
          ..jumpButtons = TimelineJumpButtons(
            unread: 120,
            mentions: 4,
            onLatest: () {},
            onNextMention: () {},
          )
          ..useView(),
      );
      await rig.controller.jumpTo(0, alignment: 0.4);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
