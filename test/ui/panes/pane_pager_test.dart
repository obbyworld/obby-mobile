import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/panes/list_divider.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';

import 'pane_harness.dart';

const _foldable = Size(673, 841);
const _tablet = Size(840, 1000);
const _desktop = Size(1280, 800);

void _showKeyboard(WidgetTester tester, double height) =>
    tester.view.viewInsets = FakeViewPadding(bottom: height);

void main() {
  group('system back', () {
    testWidgets('follows the finger to the same places', (tester) async {
      final panes = await tester.pumpPanes();
      await tester.systemBackTo(0, start: true);
      for (final progress in [0.1, 0.35, 0.8, 0.6]) {
        await tester.systemBackTo(progress);
        await tester.pump();
        expect(tester.startOf(.chat), closeTo(390 * progress, 0.01));
        expect(tester.startOf(.list), closeTo(390 * progress - 390, 0.01));
      }
      await tester.systemBack('commitBackGesture');
      expect(panes.pane, Pane.list);
      await tester.pump();
      final before = tester.startOf(.chat);
      await tester.pump(frame);
      expect(tester.startOf(.chat), inInclusiveRange(before, before + 60));
      await tester.pumpAndSettle();
      expect(tester.startOf(.list), 0);
    });

    testWidgets('gives the frames that a finger gives', (tester) async {
      final panes = await tester.pumpPanes(initialPane: Pane.side);
      final drag = await tester.dragPanes(const Offset(20, 500), const [
        Offset(slop, 0),
      ]);
      final byFinger = <double>[];
      for (var i = 0; i < 9; i++) {
        await drag.move(const [Offset(39, 0)]);
        byFinger.add(tester.startOf(.side));
      }
      await drag.gesture.cancel();
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.side);

      final byBack = <double>[];
      await tester.systemBackTo(0, start: true);
      for (var i = 1; i <= 9; i++) {
        await tester.systemBackTo(i / 10);
        await tester.pump();
        byBack.add(tester.startOf(.side));
      }
      for (var i = 0; i < 9; i++) {
        expect(byBack[i], closeTo(byFinger[i], 0.01));
      }
      await tester.systemBack('cancelBackGesture');
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.side);
      expect(tester.startOf(.side), 0);
    });

    testWidgets('walks back through the panes, then leaves the app', (
      tester,
    ) async {
      final log = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          log.add(call);
          return null;
        },
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final panes = await tester.pumpPanes(initialPane: Pane.side);
      bool appHandlesBack() =>
          log
                  .lastWhere(
                    (call) =>
                        call.method ==
                        'SystemNavigator.setFrameworkHandlesBack',
                  )
                  .arguments
              as bool;
      expect(appHandlesBack(), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.chat);
      expect(appHandlesBack(), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.list);
      expect(appHandlesBack(), isFalse);
      await tester.systemBackTo(0, start: true);
      await tester.systemBackTo(0.5);
      await tester.pump();
      expect(tester.startOf(.list), 0);
    });
  });

  group('the keyboard', () {
    testWidgets('leaves when a swipe commits, and nothing resizes on the way', (
      tester,
    ) async {
      await tester.pumpPanes();
      await tester.showKeyboard(find.byType(TextField));
      _showKeyboard(tester, 300);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(chat).dy, 544);
      expect(tester.getSize(anywhere(.list)).height, 844);

      final drag = await tester.dragPanes(
        const Offset(20, 400),
        steps(10, const Offset(30, 0)),
      );
      expect(tester.testTextInput.isVisible, isTrue);
      await drag.up();
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      for (final height in [220.0, 100.0, 0.0]) {
        _showKeyboard(tester, height);
        await tester.pump(frame);
        expect(tester.getSize(chat).height, 544);
      }
      await tester.pumpAndSettle();
      expect(tester.getSize(list).height, 844);
    });

    testWidgets('stays up when a swipe is cancelled', (tester) async {
      await tester.pumpPanes();
      await tester.showKeyboard(find.byType(TextField));
      _showKeyboard(tester, 300);
      await tester.pumpAndSettle();
      final drag = await tester.dragPanes(
        const Offset(20, 400),
        steps(4, const Offset(20, 0)),
      );
      await drag.move(steps(4, const Offset(-10, 0)));
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.getSize(chat).height, 544);
    });

    testWidgets('of something above the panes moves none of them', (
      tester,
    ) async {
      await tester.pumpPanes();
      _showKeyboard(tester, 300);
      await tester.pumpAndSettle();
      expect(tester.getSize(chat).height, 844);
    });
  });

  group('a wider window', () {
    testWidgets('slides the list over the chat', (tester) async {
      final panes = await tester.pumpPanes(size: _foldable);
      final drag = await tester.dragPanes(
        const Offset(60, 500),
        steps(6, const Offset(30, 0)),
      );
      expect(tester.startOf(.chat), 0);
      expect(tester.startOf(.list), closeTo(-352 + 180 - slop, 1));
      await drag.up();
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.list);
      await tester.tapAt(const Offset(640, 400));
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.chat);
      expect(list, findsNothing);
    });

    for (final (size, text) in const [
      (Size(720, 900), 1.0),
      (_foldable, 1.0),
      (phone, 2.0),
      (Size(720, 900), 2.0),
    ]) {
      testWidgets('keeps the side pane under the finger at $size, ${text}x', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final panes = await tester.pumpPanes(size: size);
        final drag = await tester.dragPanes(
          Offset(size.width - 40, 500),
          const [Offset(-slop, 0)],
        );
        for (final finger in [30.0, 90.0, 150.0]) {
          await drag.move([Offset(-finger, 0)]);
          expect(tester.startOf(.side), closeTo(size.width - finger, 1));
          await drag.move([Offset(finger, 0)]);
        }
        await drag.move(steps(6, const Offset(-40, 0)));
        await drag.up();
        await tester.pumpAndSettle();
        expect(panes.pane, Pane.side);
      });
    }

    testWidgets('docks the list and slides the side pane', (tester) async {
      final panes = await tester.pumpPanes(size: _tablet);
      expect(tester.startOf(.list), 0);
      expect(tester.startOf(.chat), 352);
      expect(side, findsNothing);
      panes.show(Pane.side);
      await tester.pumpAndSettle();
      expect(tester.getTopRight(side).dx, 840);
      expect(tester.startOf(.chat), 352);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(side, findsNothing);
    });

    testWidgets('has no swipes when it is expanded', (tester) async {
      final panes = await tester.pumpPanes(size: _tablet);
      await tester.dragFrom(const Offset(700, 500), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.chat);
    });

    testWidgets('shows everything on a large window', (tester) async {
      await tester.pumpPanes(size: _desktop);
      expect(tester.startOf(.list), 0);
      expect(tester.getTopRight(chat).dx, tester.startOf(.side));
      expect(tester.getTopRight(side).dx, 1280);
    });

    testWidgets('resizes the list with a drag, a tap and a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpPanes(size: _tablet);
      await tester.timedDrag(
        find.byType(ListDivider),
        const Offset(40, 0),
        const Duration(milliseconds: 200),
      );
      await tester.pump();
      final dragged = tester.getSize(list).width;
      expect(dragged, inInclusiveRange(352 + 40 - slop - 1, 352 + 40));
      expect(tester.startOf(.chat), dragged);
      await tester.tap(find.byType(ListDivider));
      await tester.pump();
      expect(tester.getSize(list).width, isIn([352, 432]));
      final before = tester.getSize(list).width;
      tester.semantics.performAction(
        find.semantics.byAction(SemanticsAction.increase),
        before == 432 ? SemanticsAction.decrease : SemanticsAction.increase,
      );
      await tester.pump();
      expect((tester.getSize(list).width - before).abs(), 20);
      handle.dispose();
    });
  });

  testWidgets('the divider stays under the finger at 200 % text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpPanes(size: const Size(1800, 1000));
    final before = tester.getCenter(find.byType(ListDivider)).dx;
    await tester.drag(find.byType(ListDivider), const Offset(60, 0));
    await tester.pump();
    expect(tester.getCenter(find.byType(ListDivider)).dx, before + 60);
  });

  testWidgets('a resize keeps the pane, the scroll offsets, focus and text', (
    tester,
  ) async {
    final panes = await tester.pumpPanes();
    await tester.enterText(find.byType(TextField), 'a draft');
    await tester.drag(find.text('message 3'), const Offset(0, -250));
    await tester.pumpAndSettle();
    final before = tester.scrollOffset(.chat);
    expect(before, greaterThan(200));
    for (final size in const [
      Size(844, 390),
      _foldable,
      Size(720, 900),
      _tablet,
      _desktop,
      Size(320, 640),
      phone,
    ]) {
      tester.resize(size);
      await tester.pumpAndSettle();
      expect(panes.pane, Pane.chat);
      expect(chat, findsOneWidget);
      expect(tester.scrollOffset(.chat), before, reason: '$size');
      expect(find.text('a draft'), findsOneWidget);
      expect(
        tester
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode
            .hasFocus,
        isTrue,
        reason: '$size',
      );
    }
  });

  testWidgets('unfolding and folding returns to the list', (tester) async {
    final panes = await tester.pumpPanes(initialPane: Pane.list);
    tester.resize(_tablet);
    await tester.pumpAndSettle();
    expect(chat, findsOneWidget);
    tester.resize(phone);
    await tester.pumpAndSettle();
    expect(panes.pane, Pane.list);
    expect(chat, findsNothing);
  });

  testWidgets('a window that gets narrow keeps the chat that was in use', (
    tester,
  ) async {
    await tester.pumpPanes(size: _tablet, initialPane: Pane.list);
    await tester.tap(find.text('message 2'));
    await tester.pump();
    tester.resize(phone);
    await tester.pumpAndSettle();
    expect(chat, findsOneWidget);
  });

  testWidgets('each pane gets only the safe areas it touches', (tester) async {
    tester.view.viewPadding = const FakeViewPadding(
      left: 40,
      right: 30,
      top: 24,
      bottom: 20,
    );
    await tester.pumpPanes(size: _desktop);
    EdgeInsets insets(Finder pane) =>
        MediaQuery.paddingOf(tester.element(pane));
    expect(insets(list), const EdgeInsets.fromLTRB(40, 24, 0, 20));
    expect(insets(chat), const EdgeInsets.fromLTRB(0, 24, 0, 20));
    expect(insets(side), const EdgeInsets.fromLTRB(0, 24, 30, 20));
  });
}
