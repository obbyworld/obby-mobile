import 'dart:math';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

import 'reorder_harness.dart';

/// The shortest thumb of the Material scrollbar.
const thumbLength = 48;

void main() {
  void phone(WidgetTester tester) {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
  }

  List<String> recordHaptics(WidgetTester tester) {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add('${call.arguments}'.split('.').last);
        }
        return null;
      },
    );
    return haptics;
  }

  void expectUnderFinger(WidgetTester tester, Offset finger, Offset grab) {
    final gap = tester.getTopLeft(anyLifted) + grab - finger;
    expect(gap.distance, lessThanOrEqualTo(1), reason: 'finger at $finger');
  }

  void expectTargetVisible(WidgetTester tester) {
    final receivingId = tester.receivingId;
    final target = receivingId == null
        ? tester.slot!
        : tester.getRect(receiving(receivingId));
    final shown = target.intersect(tester.viewport);
    expect(
      shown.height,
      greaterThan(0),
      reason: '$target is outside ${tester.viewport}',
    );
  }

  testWidgets('holding lifts the row with a haptic and moving drags it', (
    tester,
  ) async {
    phone(tester);
    final haptics = recordHaptics(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final start = tester.getTopLeft(resting('#a')) + const Offset(40, 20);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 390));
    expect(anyLifted, findsNothing);
    await tester.pump(const Duration(milliseconds: 20));
    expect(lifted('#a'), findsOneWidget);
    expect(haptics, ['mediumImpact']);
    expect(tester.slot, isNull);

    await gesture.moveBy(const Offset(0, 9));
    await tester.pump();
    expect(tester.slot, isNotNull);
    await gesture.moveTo(tester.getRect(resting('#b')).bottomCenter);
    await tester.pump();
    expect(haptics.last, 'selectionClick');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), startsWith('#b #a folder:1'));
    expect(tester.harness.actions, isEmpty);
    expect(tester.harness.taps, isEmpty);
  }, variant: touchPlatforms);

  testWidgets('letting go without moving opens the actions', (tester) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final gesture = await tester.hold('#b');
    await gesture.moveBy(const Offset(3, 4));
    await tester.pump();
    expect(tester.harness.actions, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.harness.actions, ['#b']);
    expect(tester.harness.moves, isEmpty);
    expect(tester.harness.taps, isEmpty);
    expect(anyLifted, findsNothing);
  });

  testWidgets('a short tap reaches the row and a section header never lifts', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    await tester.tap(resting('#b'));
    await tester.pumpAndSettle();
    expect(tester.harness.taps, ['#b']);
    final gesture = await tester.hold(fixedTop);
    expect(anyLifted, findsNothing);
    await gesture.up();
  });

  testWidgets('the row stays under the finger and its target in view over 300 '
      'rows', (tester) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    const grab = Offset(40, 20);
    final start = tester.getTopLeft(resting('#0-3')) + grab;
    final gesture = await tester.hold('#0-3');
    void check(Offset finger) {
      expectUnderFinger(tester, finger, grab);
      if ((finger - start).distance > 8) expectTargetVisible(tester);
    }

    final low = Offset(start.dx + 30, 795);
    await tester.glide(gesture, start, low, frames: 60, eachFrame: check);
    for (var i = 0; i < 400; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      check(low);
    }
    expect(tester.scroll.pixels, greaterThan(3000));
    const high = Offset(60, 5);
    await tester.glide(gesture, low, high, frames: 60, eachFrame: check);
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      check(high);
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.harness.moves, hasLength(1));
  });

  testWidgets('the list scrolls to its far end under a resting finger', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    final gesture = await tester.hold('#loose0');
    await gesture.moveTo(const Offset(60, 799));
    var previous = 0.0;
    var steps = 0;
    while (steps < 2000) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = tester.scroll.pixels;
      expect(now, greaterThanOrEqualTo(previous));
      expect(now - previous, lessThan(24));
      if (now == previous && steps > 5) break;
      previous = now;
      steps++;
    }
    expect(tester.scroll.pixels, tester.scroll.maxScrollExtent);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.harness.tree.nodes.last.id, '#loose0');
  });

  testWidgets('a row picked up next to an edge does not scroll by itself', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    tester.scroll.jumpTo(1000);
    await tester.pump();
    final id = tester.shownRows.lastWhere((row) => row.$2 < 760).$1;
    final gesture = await tester.hold(id, at: const Offset(40, 10));
    await gesture.moveBy(const Offset(10, 0));
    await gesture.moveBy(const Offset(0, -2));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.scroll.pixels, 1000);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('50 scripted drops land where the list showed them', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ReorderHarness(tree: bigTree(isOpen: (i) => i % 3 != 1)),
    );
    final random = Random(7);
    var landedInFolder = 0;
    var landedOnFolder = 0;
    var movedFolders = 0;
    for (var run = 0; run < 50; run++) {
      tester.scroll.jumpTo(random.nextDouble() * tester.scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      final candidates = [
        for (final (id, top) in tester.shownRows)
          if (top > 0 && top < 650 && !id.startsWith('section')) id,
      ];
      final id = candidates[random.nextInt(candidates.length)];
      final before = tester.harness.tree;
      final start = tester.getTopLeft(resting(id)) + const Offset(40, 20);
      final gesture = await tester.hold(id);
      var from = start;
      for (var leg = 0; leg < 3; leg++) {
        final to = Offset(
          20 + random.nextDouble() * 280,
          leg < 2 ? random.nextDouble() * 800 : 170 + random.nextDouble() * 460,
        );
        await tester.glide(gesture, from, to, frames: 8 + random.nextInt(30));
        from = to;
      }
      await tester.pump(const Duration(milliseconds: 200));

      final into = tester.receivingId;
      final slot = tester.slot;
      final shown = tester.shownRows
          .where((row) => row.$1 != id && !row.$1.startsWith('section'))
          .toList();
      final above = into == null
          ? shown.where((row) => row.$2 < slot!.top - 1).lastOrNull?.$1
          : null;
      final below = into == null
          ? shown.where((row) => row.$2 > slot!.top - 1).firstOrNull?.$1
          : null;
      final inFolder = into == null && tester.slotIsInFolder;
      await gesture.up();
      await tester.pumpAndSettle();

      final after = tester.harness.tree;
      final reason = 'run $run: $id between $above and $below, into $into';
      final folder = after.folderOf(id)?.id;
      if (into != null) {
        landedOnFolder++;
        expect(folder, into, reason: reason);
        expect(after.folderOf(id)!.items.first, id, reason: reason);
      } else {
        expect(folder != null, inFolder, reason: reason);
        if (inFolder) landedInFolder++;
        if (id.startsWith('folder')) movedFolders++;
        final order = [
          for (final row in rowsOf(after))
            if (row.group == null ||
                after.folders.any((f) => f.id == row.group && f.open))
              if (row.group != id) row.id,
        ];
        final index = order.indexOf(id);
        if (above != null) expect(order[index - 1], above, reason: reason);
        if (below != null) expect(order[index + 1], below, reason: reason);
      }
      final keys = [for (final row in rowsOf(after)) row.id]..sort();
      expect(keys, [for (final row in rowsOf(before)) row.id]..sort());
    }
    expect(landedInFolder, greaterThan(5));
    expect(landedOnFolder, greaterThan(2));
    expect(movedFolders, greaterThan(1));
  });

  testWidgets('100 ordinary scrolls start no drag', (tester) async {
    phone(tester);
    final haptics = recordHaptics(tester);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    final random = Random(3);
    for (var run = 0; run < 100; run++) {
      final start = Offset(
        20 + random.nextDouble() * 220,
        150 + random.nextDouble() * 500,
      );
      final gesture = await tester.startGesture(start);
      await tester.pump(Duration(milliseconds: random.nextInt(200)));
      final speed = 60 + random.nextDouble() * 1500;
      final direction = random.nextDouble() < 0.6 ? -1 : 1;
      final frames = 25 + random.nextInt(30);
      for (var i = 0; i < frames; i++) {
        await gesture.moveBy(
          Offset(random.nextDouble() - 0.5, direction * speed * 0.016),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(anyLifted, findsNothing, reason: 'run $run at $speed px/s');
      }
      await gesture.up();
      await tester.pump(Duration(milliseconds: random.nextInt(400)));
    }
    expect(haptics, isEmpty);
    await tester.pumpAndSettle();
    expect(tester.harness.moves, isEmpty);
    expect(tester.harness.actions, isEmpty);
  }, variant: touchPlatforms);

  testWidgets('holding to stop a fling lifts nothing', (tester) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    await tester.flingFrom(const Offset(100, 600), const Offset(0, -300), 3000);
    await tester.pump(const Duration(milliseconds: 100));
    final gesture = await tester.startGesture(const Offset(100, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(anyLifted, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    final again = await tester.startGesture(const Offset(100, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(anyLifted, findsOneWidget);
    await again.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the scrollbar thumb follows the finger and never lifts a row', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    expect(
      tester.scroll.maxScrollExtent,
      2 * headerExtent + 20 * headerExtent + 300 * itemExtent - 800,
    );
    await tester.dragFrom(const Offset(100, 500), const Offset(0, -100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final gesture = await tester.startGesture(const Offset(317, 10));
    await tester.pump(const Duration(milliseconds: 500));
    expect(anyLifted, findsNothing);
    await gesture.moveBy(const Offset(0, 4));
    await tester.pump();
    final before = tester.scroll.pixels;
    final range = tester.scroll.maxScrollExtent;
    for (var moved = 4; moved <= 400; moved += 4) {
      await gesture.moveBy(const Offset(0, 4));
      await tester.pump(const Duration(milliseconds: 16));
      final share = (tester.scroll.pixels - before) / range;
      expect(share, closeTo(moved / (800 - thumbLength), 0.0015));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a closed folder opens under a resting finger and closes again', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree(open: false)));
    final gesture = await tester.hold('#a');
    final header = tester.getRect(resting('folder:1'));
    await gesture.moveTo(header.center);
    await tester.pump(const Duration(milliseconds: 400));
    expect(receiving('folder:1'), findsOneWidget);
    expect(resting('#c'), findsNothing);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
    expect(resting('#c'), findsOneWidget);
    final opened = tester.getRect(receiving('folder:1'));
    expect(opened.contains(header.center), isTrue);

    await gesture.moveTo(tester.getRect(resting('#e')).bottomCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pumpAndSettle();
    expect(resting('#c'), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.harness.tree.folders.single.open, isFalse);
    expect(tester.harness.tree.folderOf('#a'), isNull);
  });

  testWidgets('a drop inside a folder opened by hovering keeps it open', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree(open: false)));
    final gesture = await tester.hold('#a');
    await gesture.moveTo(tester.getCenter(resting('folder:1')));
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pumpAndSettle();
    await gesture.moveTo(
      tester.getRect(resting('#c')).bottomCenter - const Offset(0, 4),
    );
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), '#b folder:1(#c #a #d) #e #f');
    expect(resting('#a'), findsOneWidget);
  });

  testWidgets('closing a hovered folder keeps the rows under the finger', (
    tester,
  ) async {
    phone(tester);
    final tree = const OrderTree()
        .including([for (var i = 0; i < 40; i++) '#$i'])
        .createFolder('F', holding: '#5')
        .place('#6', const Placement(group: 'folder:1'))
        .setFolderOpen('folder:1', open: false);
    await tester.pumpWidget(ReorderHarness(tree: tree));
    tester.scroll.jumpTo(200);
    await tester.pump();
    final gesture = await tester.hold('#14');
    await gesture.moveTo(tester.getCenter(resting('folder:1')));
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pumpAndSettle();
    expect(resting('#6'), findsOneWidget);
    await gesture.moveTo(const Offset(60, 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final below = tester.shownRows
        .where((row) => row.$2 > 400 && row.$2 < 750 && row.$1 != '#14')
        .toList();
    await tester.pump(const Duration(milliseconds: 200));
    expect(resting('#6'), findsOneWidget);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      for (final (id, top) in below) {
        expect(tester.getTopLeft(resting(id)).dy, closeTo(top, 1), reason: id);
      }
    }
    expect(resting('#6'), findsNothing);
    expect(tester.scroll.pixels, 200 - 2 * itemExtent);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('dragging an open folder folds it and moves it whole', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final gesture = await tester.hold('folder:1');
    expect(resting('#c'), findsOneWidget);
    await gesture.moveBy(const Offset(0, 10));
    await tester.pumpAndSettle();
    expect(resting('#c'), findsNothing);
    await gesture.moveTo(tester.getRect(resting('#a')).topCenter);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), 'folder:1(#c #d) #a #b #e #f');
    expect(resting('#c'), findsOneWidget);
  });

  testWidgets('a folder never drops into another folder', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      ReorderHarness(tree: smallTree().createFolder('G', holding: '#e')),
    );
    final gesture = await tester.hold('folder:2');
    await tester.glide(
      gesture,
      tester.getTopLeft(resting('folder:2')),
      const Offset(60, 10),
      frames: 60,
      eachFrame: (_) => expect(tester.receivingId, isNull),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), startsWith('folder:2(#e) #a #b'));
  });

  testWidgets('a channel leaves the last folder past its end', (tester) async {
    phone(tester);
    final tree = smallTree().place('folder:1', const Placement());
    await tester.pumpWidget(ReorderHarness(tree: tree));
    final gesture = await tester.hold('#c');
    await gesture.moveTo(tester.getCenter(resting(fixedEnd)));
    await tester.pump();
    expect(tester.slotIsInFolder, isFalse);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), '#a #b #e #f folder:1(#d) #c');
  });

  testWidgets('undo puts the row back', (tester) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final before = show(tester.harness.tree);
    final gesture = await tester.hold('#c');
    await gesture.moveTo(tester.getRect(resting('#a')).topCenter);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), isNot(before));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), before);
  });

  group('puts everything back when', () {
    late OrderTreeSnapshot before;

    Future<TestGesture> dragAway(WidgetTester tester) async {
      phone(tester);
      await tester.pumpWidget(ReorderHarness(tree: bigTree()));
      before = OrderTreeSnapshot(tester);
      final gesture = await tester.hold('#0-2');
      await gesture.moveTo(const Offset(60, 500));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.slot, isNotNull);
      return gesture;
    }

    testWidgets('the system cancels the touch', (tester) async {
      final gesture = await dragAway(tester);
      await gesture.cancel();
      await tester.pumpAndSettle();
      before.expectSame(tester);
    });

    testWidgets('the finger lets go beside the list', (tester) async {
      final gesture = await dragAway(tester);
      await gesture.moveTo(const Offset(390, 500));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      before.expectSame(tester);
    });

    testWidgets('the screen turns', (tester) async {
      final gesture = await dragAway(tester);
      tester.view.physicalSize = const Size(800, 400);
      await tester.pumpAndSettle();
      expect(anyLifted, findsNothing);
      await gesture.moveTo(const Offset(60, 100));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.harness.moves, isEmpty);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpAndSettle();
      before.expectSame(tester);
    });
  });

  testWidgets('the screen turns with reduced motion', (tester) async {
    phone(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    final gesture = await tester.hold('#0-2');
    await gesture.moveTo(const Offset(60, 500));
    await tester.pump();
    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    expect(anyLifted, findsNothing);
    expect(tester.harness.moves, isEmpty);
    await gesture.up();
  });

  testWidgets('no actions open for a row that left while it was held', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final gesture = await tester.hold('#a');
    tester.harness.replace(bigTree());
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.harness.actions, isEmpty);
  });

  testWidgets('a second finger changes nothing during a drag', (tester) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: bigTree()));
    final gesture = await tester.hold('#0-2');
    await gesture.moveTo(const Offset(60, 420));
    await tester.pump();
    final slot = tester.slot;
    final second = await tester.startGesture(const Offset(150, 500));
    await second.moveBy(const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 500));
    await second.up();
    await tester.tapAt(const Offset(150, 500));
    await tester.pump();
    expect(tester.slot, slot);
    expect(tester.scroll.pixels, 0);
    expect(tester.harness.taps, isEmpty);
    expect(anyLifted, findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.harness.moves, hasLength(1));
  });

  testWidgets('data that arrives during a drag waits for the drop', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final gesture = await tester.hold('#a');
    await gesture.moveTo(
      tester.getRect(resting('#e')).bottomCenter - const Offset(0, 4),
    );
    await tester.pumpAndSettle();
    final shown = tester.shownRows;
    tester.harness.replace(
      tester.harness.tree
          .including(['#new'])
          .place('#new', const Placement(before: '#b'))
          .place('#f', const Placement(before: '#b')),
    );
    await tester.pumpAndSettle();
    expect(tester.shownRows, shown);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), contains('#a #f #b'));
    expect(resting('#new'), findsOneWidget);
  });

  testWidgets('a row that is gone at the drop moves nothing', (tester) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final gesture = await tester.hold('#a');
    await gesture.moveTo(tester.getCenter(resting('#e')));
    await tester.pump();
    tester.harness.replace(bigTree());
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.harness.moves, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the list can leave the screen during a drag', (tester) async {
    phone(tester);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final gesture = await tester.hold('#a');
    await gesture.moveTo(const Offset(60, 300));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await gesture.moveTo(const Offset(60, 350));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('screen readers get move and more actions on every row', (
    tester,
  ) async {
    phone(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    void act(String id, String label) {
      final node = tester.getSemantics(resting(id));
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: node.id,
          arguments: CustomSemanticsAction.getIdentifier(
            CustomSemanticsAction(label: label),
          ),
        ),
      );
    }

    act('#e', 'Move up');
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), '#a #b #e folder:1(#c #d) #f');
    act('#d', 'Move down');
    await tester.pumpAndSettle();
    expect(show(tester.harness.tree), '#a #b #e folder:1(#c) #d #f');
    act('#a', 'Move to folder');
    act('#a', 'More actions');
    expect(tester.harness.toGroup, ['#a']);
    expect(tester.harness.actions, ['#a']);
    handle.dispose();
  });

  testWidgets('with reduced motion rows part at once', (tester) async {
    phone(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(ReorderHarness(tree: smallTree()));
    final top = tester.getTopLeft(resting('#a'));
    final gesture = await tester.hold('#a');
    await gesture.moveTo(tester.getRect(resting('#b')).bottomCenter);
    await tester.pump();
    expect(tester.getTopLeft(resting('#b')), top);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  for (final direction in TextDirection.values) {
    testWidgets('a horizontal list reorders in ${direction.name}', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(800, 360);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ReorderHarness(
          tree: bigTree(isOpen: (_) => false),
          axis: Axis.horizontal,
          textDirection: direction,
        ),
      );
      final forward = direction == TextDirection.ltr ? 1 : -1;
      final gesture = await tester.hold('#loose0');
      final start = tester.getTopLeft(anyLifted) + const Offset(40, 20);
      await tester.glide(
        gesture,
        start,
        Offset(direction == TextDirection.ltr ? 795 : 5, 30),
        eachFrame: (finger) =>
            expectUnderFinger(tester, finger, const Offset(40, 20)),
      );
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.scroll.pixels, tester.scroll.maxScrollExtent);
      await gesture.moveBy(Offset(-40.0 * forward, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.harness.tree.nodes.last.id, '#loose0');
    });
  }
}

/// The order, the scroll position and the place of every row on screen.
class OrderTreeSnapshot {
  new(WidgetTester tester)
    : _order = show(tester.harness.tree),
      _rows = tester.shownRows,
      _pixels = tester.scroll.pixels;

  final String _order;
  final List<(String, double)> _rows;
  final double _pixels;

  void expectSame(WidgetTester tester) {
    expect(show(tester.harness.tree), _order);
    expect(tester.shownRows, _rows);
    expect(tester.scroll.pixels, _pixels);
    expect(tester.slot, isNull);
    expect(anyLifted, findsNothing);
    expect(tester.harness.moves, isEmpty);
  }
}
