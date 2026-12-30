import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';

import 'pane_harness.dart';

const _middle = Offset(60, 500);

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('the chat stays under the finger at $width', (tester) async {
      await tester.pumpPanes(size: Size(width, 800));
      final drag = await tester.dragPanes(_middle, const []);
      var finger = 0.0;
      for (final step in [7.0, 20.0, 45.0, 90.0, 3.0, -30.0, -80.0, 60.0]) {
        finger += step;
        await drag.move([Offset(step, 1)]);
        final expected = math.max(0, finger - slop);
        expect(tester.startOf(.chat), closeTo(expected, 1));
        expect(tester.startOf(.list), closeTo(expected - width, 1));
      }
      await drag.up();
    });
  }

  testWidgets('one drag can cross the chat to the other pane', (tester) async {
    await tester.pumpPanes();
    final drag = await tester.dragPanes(
      const Offset(195, 500),
      steps(5, const Offset(20, 0)),
    );
    expect(tester.startOf(.chat), closeTo(100 - slop, 1));
    await drag.move(steps(10, const Offset(-20, 0)));
    expect(tester.startOf(.chat), closeTo(-100 - slop, 1));
    expect(tester.startOf(.side), closeTo(390 - 100 - slop, 1));
    await drag.up();
  });

  testWidgets('a drag past the end keeps the finger', (tester) async {
    await tester.pumpPanes(initialPane: Pane.list);
    final drag = await tester.dragPanes(
      const Offset(200, 500),
      steps(5, const Offset(20, 0)),
    );
    expect(tester.startOf(.list), 0);
    await drag.move(steps(8, const Offset(-20, 0)));
    expect(tester.startOf(.list), closeTo(-(60 + slop), 1));
    await drag.up();
  });

  for (final (name, step) in [
    ('slow', 1.0),
    ('moderate', 3.0),
    ('fast', 20.0),
  ]) {
    testWidgets('a $name pull back at 80 % puts the chat back', (tester) async {
      final panes = await tester.pumpPanes();
      final drag = await tester.dragPanes(
        const Offset(20, 500),
        steps(11, const Offset(30, 0)),
      );
      expect(tester.startOf(.chat) / 390, closeTo(0.8, 0.01));
      await drag.move(steps(8, Offset(-step, 0)));
      await drag.up();
      expect(panes.pane, Pane.chat);
      await tester.pumpAndSettle();
      expect(tester.startOf(.chat), 0);
      expect(list, findsNothing);
    });
  }

  testWidgets('a short flick goes to the next pane', (tester) async {
    final panes = await tester.pumpPanes();
    final drag = await tester.dragPanes(
      _middle,
      steps(4, const Offset(-15, 0)),
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(panes.pane, Pane.side);
    expect(tester.startOf(.side), 0);
  });

  testWidgets('two quick swipes cross two panes', (tester) async {
    final panes = await tester.pumpPanes(initialPane: Pane.list);
    for (var swipe = 0; swipe < 2; swipe++) {
      final drag = await tester.dragPanes(
        const Offset(300, 500),
        steps(6, const Offset(-20, 0)),
      );
      await drag.up();
      for (var i = 0; i < 7; i++) {
        await tester.pump(frame);
      }
    }
    await tester.pumpAndSettle();
    expect(panes.pane, Pane.side);
  });

  testWidgets('settling never passes the pane or jumps', (tester) async {
    await tester.pumpPanes();
    final drag = await tester.dragPanes(
      const Offset(20, 500),
      steps(5, const Offset(60, 0)),
    );
    await drag.up();
    var last = tester.startOf(.chat);
    for (var i = 0; i < 40; i++) {
      await tester.pump(frame);
      final now = tester.startOf(.chat);
      expect(now, inInclusiveRange(last, 390));
      expect(now - last, lessThan(80));
      last = now;
    }
    expect(last, 390);
  });

  testWidgets('a touch while settling holds the pane where it is', (
    tester,
  ) async {
    final panes = await tester.pumpPanes();
    final first = await tester.dragPanes(
      const Offset(20, 500),
      steps(8, const Offset(30, 0)),
    );
    await first.up();
    await tester.pump(frame);
    await tester.pump(frame);
    final grabbed = tester.startOf(.chat);
    expect(grabbed, inExclusiveRange(222, 372));

    final second = await tester.dragPanes(const Offset(200, 500), const []);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.startOf(.chat), closeTo(grabbed, 0.1));
    var finger = 0.0;
    for (final step in [-4.0, -30.0, -30.0]) {
      finger += step;
      await second.move([Offset(step, 0)]);
      expect(tester.startOf(.chat), closeTo(grabbed + finger, 1));
    }
    await second.up();
    await tester.pumpAndSettle();
    expect(panes.pane, Pane.chat);
  });

  testWidgets('a touch the system takes away puts the panes back', (
    tester,
  ) async {
    final panes = await tester.pumpPanes();
    final drag = await tester.dragPanes(_middle, steps(8, const Offset(35, 0)));
    await drag.gesture.cancel();
    await tester.pumpAndSettle();
    expect(panes.pane, Pane.chat);
    expect(tester.startOf(.chat), 0);
  });

  for (final angle in [10, 15, 20, 25]) {
    for (final speed in [6.0, 40.0]) {
      testWidgets('$angle degrees at $speed px a frame moves the panes', (
        tester,
      ) async {
        await tester.pumpPanes();
        final direction = Offset.fromDirection(-angle * math.pi / 180, speed);
        final drag = await tester.dragPanes(
          const Offset(20, 700),
          steps((160 / speed).ceil(), direction),
        );
        expect(tester.startOf(.chat), greaterThan(100));
        expect(tester.scrollOffset(.chat), 0);
        await drag.up();
      });
    }
  }

  for (final angle in [30, 40, 50, 60]) {
    for (final speed in [6.0, 40.0]) {
      testWidgets('$angle degrees at $speed px a frame scrolls the list', (
        tester,
      ) async {
        await tester.pumpPanes(initialPane: Pane.side);
        final direction = Offset.fromDirection(-angle * math.pi / 180, speed);
        final drag = await tester.dragPanes(
          const Offset(20, 700),
          steps((160 / speed).ceil(), direction),
        );
        expect(tester.startOf(.side), 0);
        expect(tester.scrollOffset(.side), greaterThan(30));
        await drag.up();
      });
    }
  }

  testWidgets('a code block keeps its swipe, even at its end', (tester) async {
    await tester.pumpPanes();
    final start = tester.getCenter(code);
    final towardsList = await tester.dragPanes(
      start,
      steps(6, const Offset(30, 0)),
    );
    expect(tester.startOf(.chat), 0);
    await towardsList.up();

    final towardsSide = await tester.dragPanes(
      start,
      steps(4, const Offset(-30, 0)),
    );
    expect(tester.startOf(.chat), 0);
    expect(tester.getTopLeft(find.byType(Placeholder).first).dx, lessThan(0));
    await towardsSide.up();
  });

  testWidgets('a code block that fits lets the panes swipe', (tester) async {
    await tester.pumpPanes();
    final drag = await tester.dragPanes(
      tester.getCenter(find.byKey(const ValueKey('short code'))),
      steps(4, const Offset(30, 0)),
    );
    expect(tester.startOf(.chat), closeTo(120 - slop, 1));
    await drag.up();
  });

  testWidgets('a touch that stops a fling leaves the panes alone', (
    tester,
  ) async {
    await tester.pumpPanes(initialPane: Pane.side);
    await tester.fling(side, const Offset(0, -300), 3000);
    await tester.pump(frame);
    await tester.pump(frame);
    final caught = await tester.dragPanes(
      _middle,
      steps(5, const Offset(30, 0)),
    );
    expect(tester.startOf(.side), 0);
    await caught.up();
    await tester.pumpAndSettle();

    final rested = await tester.dragPanes(
      _middle,
      steps(5, const Offset(30, 0)),
    );
    expect(tester.startOf(.side), greaterThan(100));
    await rested.up();
  });

  testWidgets('a list that was hidden while it moved blocks no swipe', (
    tester,
  ) async {
    final panes = await tester.pumpPanes(initialPane: Pane.side);
    await tester.fling(side, const Offset(0, -300), 3000);
    await tester.pump(frame);
    panes.show(Pane.chat);
    await tester.pumpAndSettle();
    final drag = await tester.dragPanes(_middle, steps(5, const Offset(30, 0)));
    expect(tester.startOf(.chat), closeTo(150 - slop, 1));
    await drag.up();
  });

  testWidgets('the edges and the bottom belong to the system', (tester) async {
    tester.view
      ..systemGestureInsets = const FakeViewPadding(
        left: 30,
        right: 30,
        bottom: 32,
      )
      ..viewPadding = const FakeViewPadding(bottom: 24);
    await tester.pumpPanes();
    for (final start in const [
      Offset(20, 400),
      Offset(375, 400),
      Offset(195, 820),
    ]) {
      final drag = await tester.dragPanes(start, steps(3, const Offset(20, 0)));
      expect(tester.startOf(.chat), 0, reason: '$start');
      await drag.up();
    }
    final drag = await tester.dragPanes(
      const Offset(31, 400),
      steps(3, const Offset(20, 0)),
    );
    expect(tester.startOf(.chat), greaterThan(0));
    await drag.up();
  });

  testWidgets('scroll offsets survive a round trip', (tester) async {
    final panes = await tester.pumpPanes(initialPane: Pane.list);
    await tester.drag(list, const Offset(0, -700));
    await tester.pumpAndSettle();
    final offset = tester.scrollOffset(.list);
    expect(offset, greaterThan(600));
    panes.show(Pane.side);
    await tester.pumpAndSettle();
    await tester.drag(side, const Offset(0, -500));
    await tester.pumpAndSettle();
    final sideOffset = tester.scrollOffset(.side);

    for (var i = 0; i < 2; i++) {
      final drag = await tester.dragPanes(
        const Offset(20, 500),
        steps(10, const Offset(30, 0)),
      );
      await drag.up();
      await tester.pumpAndSettle();
    }
    expect(panes.pane, Pane.list);
    expect(tester.scrollOffset(.list), offset);
    expect(tester.scrollOffset(.side), sideOffset);
  });

  testWidgets('a swipe builds no pane again', (tester) async {
    var builds = 0;
    await tester.pumpPanes(onChatBuilt: () => builds++);
    final before = builds;
    final drag = await tester.dragPanes(
      const Offset(20, 500),
      steps(10, const Offset(30, 0)),
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(builds, before);
  });

  testWidgets('a hidden pane stops its tickers', (tester) async {
    await tester.pumpPanes();
    bool ticks(String pane) => TickerMode.valuesOf(
      tester.element(find.byKey(ValueKey(pane), skipOffstage: false)),
    ).enabled;
    expect((ticks('list'), ticks('chat'), ticks('side')), (false, true, false));
    final drag = await tester.dragPanes(_middle, steps(4, const Offset(30, 0)));
    expect((ticks('list'), ticks('chat'), ticks('side')), (true, true, false));
    await drag.up();
  });

  testWidgets('a right-to-left window is the mirror image', (tester) async {
    final panes = await tester.pumpPanes(direction: TextDirection.rtl);
    final drag = await tester.dragPanes(
      const Offset(350, 500),
      steps(8, const Offset(-30, 0)),
    );
    expect(tester.startOf(.chat), closeTo(-(240 - slop), 1));
    await drag.up();
    await tester.pumpAndSettle();
    expect(panes.pane, Pane.list);
    expect(tester.startOf(.list), 0);
  });

  testWidgets('with reduced motion the finger tracks and panes do not slide', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final panes = await tester.pumpPanes();
    final drag = await tester.dragPanes(
      const Offset(20, 500),
      steps(10, const Offset(30, 0)),
    );
    expect(tester.startOf(.chat), closeTo(300 - slop, 1));
    await drag.up();
    await tester.pump();
    expect(tester.startOf(.list), 0);
    expect(chat, findsNothing);
    panes.show(Pane.chat);
    await tester.pump();
    expect(tester.startOf(.chat), 0);
    await tester.pumpAndSettle();
  });

  testWidgets('a mouse drag leaves the panes alone', (tester) async {
    await tester.pumpPanes();
    final gesture = await tester.startGesture(_middle, kind: .mouse);
    await gesture.moveBy(const Offset(200, 0));
    await tester.pump();
    expect(tester.startOf(.chat), 0);
    await gesture.up();
  });
}
