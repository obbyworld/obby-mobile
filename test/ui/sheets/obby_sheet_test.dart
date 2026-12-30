import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const _phone = Size(390, 844);
const _top = 47.0;
const _home = 34.0;

final Finder _content = find.byKey(const ValueKey('content'));
final Finder _surface = find
    .ancestor(of: _content, matching: find.byType(Material))
    .first;
final Finder _handle = find.bySemanticsLabel(RegExp('Dismiss|Expand')).last;

void main() {
  late BuildContext page;

  Future<void> pumpPage(WidgetTester tester, {Size size = _phone}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..viewPadding = const FakeViewPadding(top: _top, bottom: _home);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) {
            page = context;
            return const Scaffold(body: Text('page'));
          },
        ),
      ),
    );
  }

  Future<void> openActions(
    WidgetTester tester, {
    double height = 200,
    bool withField = false,
  }) async {
    showObbySheet<void>(
      page,
      title: 'Actions',
      child: SizedBox(
        key: const ValueKey('content'),
        height: height,
        child: withField
            ? const Align(alignment: .topCenter, child: TextField())
            : null,
      ),
    ).ignore();
    await tester.pumpAndSettle();
  }

  Future<void> openList(WidgetTester tester) async {
    showObbyListSheet<void>(
      page,
      title: 'Members',
      builder: (context, scroll) => ListView.builder(
        key: const ValueKey('content'),
        controller: scroll,
        itemExtent: 50,
        itemCount: 100,
        itemBuilder: (context, index) => Text('row $index'),
      ),
    ).ignore();
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester) => tester.getTopLeft(_surface).dy;

  Future<double> openAt(
    WidgetTester tester,
    Future<void> Function(WidgetTester) open,
  ) async {
    await pumpPage(tester);
    await open(tester);
    return top(tester);
  }

  testWidgets('a sheet is as tall as its content', (tester) async {
    await pumpPage(tester);
    await openActions(tester);
    expect(tester.getRect(_content).bottom, 844 - _home);
    expect(tester.getRect(_content).height, 200);
    expect(tester.getRect(_surface).bottom, 844);
    expect(find.text('Actions').hitTestable(), findsOneWidget);
  });

  testWidgets('a sheet with too much content stops under the status bar', (
    tester,
  ) async {
    await pumpPage(tester);
    await openActions(tester, height: 2000);
    expect(top(tester), greaterThan(_top));
    await tester.drag(_surface, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(_content).top, lessThan(top(tester)));
  });

  testWidgets('a list sheet stops at half and at full height', (tester) async {
    final half = await openAt(tester, openList);
    const room = 844 - _top - 8;
    expect(half, closeTo(844 - room / 2, 1));
    await tester.fling(_content, const Offset(0, -150), 1000);
    await tester.pumpAndSettle();
    expect(top(tester), closeTo(_top + 8, 1));
  });

  testWidgets('a list scrolls once the sheet is full', (tester) async {
    await openAt(tester, openList);
    await tester.tap(_handle);
    await tester.pumpAndSettle();
    expect(top(tester), closeTo(_top + 8, 1));
    await tester.drag(_content, const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(find.text('row 0').hitTestable(), findsNothing);
    expect(top(tester), closeTo(_top + 8, 1));
  });

  testWidgets('pulling a list down at its top closes the sheet', (
    tester,
  ) async {
    await openAt(tester, openList);
    final gesture = await tester.startGesture(tester.getCenter(_content));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    final before = top(tester);
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    expect(top(tester), closeTo(before + 90, 1));
    await gesture.moveBy(const Offset(0, 200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_content, findsNothing);
  });

  testWidgets('the handle follows the finger, and a short pull comes back', (
    tester,
  ) async {
    final rest = await openAt(tester, openActions);
    final gesture = await tester.startGesture(tester.getCenter(_handle));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    final before = top(tester);
    for (var i = 1; i <= 4; i++) {
      await gesture.moveBy(const Offset(0, 15));
      await tester.pump();
      expect(top(tester), closeTo(before + 15 * i, 1));
    }
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(top(tester), closeTo(rest, 1));
  });

  testWidgets('a flick on the handle closes the sheet', (tester) async {
    await openAt(tester, openActions);
    await tester.fling(_handle, const Offset(0, 80), 1200);
    await tester.pumpAndSettle();
    expect(_content, findsNothing);
    expect(find.text('page').hitTestable(), findsOneWidget);
  });

  testWidgets('a tap outside closes the sheet', (tester) async {
    await openAt(tester, openActions);
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    expect(_content, findsNothing);
  });

  testWidgets('a sheet that must stay comes back after a pull', (tester) async {
    await pumpPage(tester);
    showObbySheet<void>(
      page,
      child: const PopScope(
        canPop: false,
        child: SizedBox(key: ValueKey('content'), height: 200),
      ),
    ).ignore();
    await tester.pumpAndSettle();
    final rest = top(tester);
    await tester.fling(_handle, const Offset(0, 80), 1200);
    await tester.pumpAndSettle();
    expect(top(tester), closeTo(rest, 1));
  });

  testWidgets('a sheet rises with the keyboard and keeps its height', (
    tester,
  ) async {
    await pumpPage(tester);
    await openActions(tester, withField: true);
    final rest = tester.getRect(_surface);
    for (final keyboard in [100.0, 200.0, 336.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pump();
      expect(top(tester), closeTo(rest.top - keyboard, 0.1));
      expect(
        tester.getRect(find.byType(TextField)).bottom,
        lessThanOrEqualTo(844 - keyboard),
      );
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
    }
  });

  testWidgets('a full sheet gets shorter above the keyboard', (tester) async {
    await openAt(tester, openList);
    await tester.tap(_handle);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pump();
    expect(top(tester), closeTo(_top + 8, 1));
    expect(tester.getRect(_content).bottom, closeTo(844 - 336, 1));
  });

  testWidgets('a landscape phone keeps the field in use above the keyboard', (
    tester,
  ) async {
    await pumpPage(tester, size: const Size(844, 390));
    await openActions(tester, withField: true, height: 300);
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 230);
    await tester.pumpAndSettle();
    expect(top(tester), greaterThanOrEqualTo(_top));
    expect(tester.getRect(_surface).width, 640);
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
  });

  for (final width in [673.0, 840.0, 1280.0]) {
    testWidgets('at $width a sheet is a centred dialog', (tester) async {
      await pumpPage(tester, size: Size(width, 841));
      await openActions(tester);
      final rect = tester.getRect(_surface);
      expect(rect.center.dx, closeTo(width / 2, 1));
      expect(rect.center.dy, closeTo(841 / 2, 1));
      expect(rect.width, 480);
      expect(rect.height, lessThan(300));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(_content, findsNothing);
    });
  }

  testWidgets('unfolding keeps what was typed and scrolled', (tester) async {
    await pumpPage(tester);
    await openActions(tester, withField: true);
    await tester.enterText(find.byType(TextField), 'a topic');
    tester.view.physicalSize = const Size(840, 844);
    await tester.pumpAndSettle();
    expect(find.text('a topic'), findsOneWidget);
    expect(tester.getRect(_surface).width, 480);
    tester.view.physicalSize = _phone;
    await tester.pumpAndSettle();
    expect(find.text('a topic'), findsOneWidget);
    expect(tester.getRect(_surface).width, 390);
  });

  testWidgets('with reduced motion a sheet fades in place', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpPage(tester);
    showObbySheet<void>(
      page,
      child: const SizedBox(key: ValueKey('content'), height: 200),
    ).ignore();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final early = top(tester);
    await tester.pumpAndSettle();
    expect(top(tester), early);
  });

  testWidgets('a sheet meets the touch and label guidelines at 200 % text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpPage(tester, size: const Size(320, 640));
    await openActions(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  group('a destructive action', () {
    Future<bool?> answer(
      WidgetTester tester,
      Future<void> Function() act,
    ) async {
      await pumpPage(tester, size: const Size(320, 640));
      bool? answer;
      confirmDestructive(
        page,
        title: 'Leave #general?',
        message: 'You can join again later',
        action: 'Leave channel',
      ).then((confirmed) => answer = confirmed).ignore();
      await tester.pumpAndSettle();
      await act();
      await tester.pumpAndSettle();
      return answer;
    }

    testWidgets('runs after its own verb', (tester) async {
      expect(
        await answer(tester, () => tester.tap(find.text('Leave channel'))),
        isTrue,
      );
    });

    testWidgets('does not run after cancel, a tap outside or back', (
      tester,
    ) async {
      for (final act in [
        () => tester.tap(find.text('Cancel')),
        () => tester.tapAt(const Offset(5, 5)),
        () => tester.binding.handlePopRoute(),
      ]) {
        expect(await answer(tester, act), isFalse);
      }
    });

    testWidgets('can be answered at 200 % text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      expect(
        await answer(tester, () async {
          await tester.ensureVisible(find.text('Leave channel'));
          await tester.tap(find.text('Leave channel'));
        }),
        isTrue,
      );
    });
  });
}
