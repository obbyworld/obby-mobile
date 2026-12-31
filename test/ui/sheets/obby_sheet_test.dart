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
final Finder _handle = find.bySemanticsLabel('Dismiss').last;

void main() {
  late BuildContext page;

  Future<void> pumpPage(WidgetTester tester, {Size size = _phone}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..padding = const FakeViewPadding(top: _top, bottom: _home)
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

  testWidgets('a dialog is as tall as its content while the window has room', (
    tester,
  ) async {
    await pumpPage(tester, size: const Size(820, 1180));
    await openActions(tester, height: 800);
    expect(tester.getSize(_content).height, 800);
    expect(find.byType(Scrollable), findsOneWidget);
    expect(tester.getSize(_surface).height, greaterThan(800));
    expect(tester.getSize(_surface).height, lessThan(900));
  });

  testWidgets('a sheet is as tall as its content, above the system bar', (
    tester,
  ) async {
    await pumpPage(tester);
    await openActions(tester);
    expect(tester.getRect(_content), const Rect.fromLTRB(0, 610, 390, 810));
    expect(tester.getRect(_surface).bottom, 844);
  });

  testWidgets('a sheet with too much content scrolls under the status bar', (
    tester,
  ) async {
    await pumpPage(tester);
    await openActions(tester, height: 2000);
    expect(top(tester), greaterThanOrEqualTo(_top));
    final before = tester.getRect(_content).top;
    await tester.drag(_surface, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(_content).top, lessThan(before - 200));
  });

  testWidgets('a list opens at half and grows to full height', (tester) async {
    await pumpPage(tester);
    await openList(tester);
    expect(top(tester), inInclusiveRange(400, 440));
    await tester.fling(_content, const Offset(0, -150), 1000);
    await tester.pumpAndSettle();
    expect(top(tester), closeTo(_top, 1));
    await tester.drag(_content, const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(find.text('row 0').hitTestable(), findsNothing);
    expect(top(tester), closeTo(_top, 1));
  });

  testWidgets('pulling a list down at its top closes the sheet', (
    tester,
  ) async {
    await pumpPage(tester);
    await openList(tester);
    final gesture = await tester.startGesture(tester.getCenter(_content));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    final before = top(tester);
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    expect(top(tester), closeTo(before + 90, 1));
    await gesture.moveBy(const Offset(0, 170));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_content, findsNothing);
  });

  testWidgets('a short pull on the handle comes back', (tester) async {
    await pumpPage(tester);
    await openActions(tester);
    final rest = top(tester);
    final gesture = await tester.startGesture(tester.getCenter(_handle));
    await gesture.moveBy(const Offset(0, 20));
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(tester), greaterThan(rest + 30));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(top(tester), rest);
  });

  for (final (name, open) in [('content', openActions), ('list', openList)]) {
    testWidgets('a $name sheet closes by drag, tap outside, button and back', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      for (final close in [
        () => tester.fling(_handle, const Offset(0, 80), 1200),
        () => tester.tapAt(const Offset(200, 100)),
        () async => tester.semantics.tap(find.semantics.byLabel('Dismiss')),
        () => tester.binding.handlePopRoute(),
      ]) {
        await pumpPage(tester);
        await open(tester);
        await close();
        await tester.pumpAndSettle();
        expect(_content, findsNothing);
      }
      semantics.dispose();
    });
  }

  testWidgets('a field stays above the keyboard', (tester) async {
    for (final (size, keyboard) in const [
      (_phone, 336.0),
      (Size(844, 390), 200.0),
    ]) {
      await pumpPage(tester, size: size);
      await openActions(tester, withField: true);
      await tester.showKeyboard(find.byType(TextField));
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(
        tester.getRect(find.byType(TextField)).bottom,
        lessThanOrEqualTo(size.height - keyboard),
      );
      await tester.binding.handlePopRoute();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a list ends above the keyboard', (tester) async {
    await pumpPage(tester);
    await openList(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pumpAndSettle();
    expect(top(tester), greaterThanOrEqualTo(_top));
    expect(tester.getRect(_content).bottom, 844 - 336);
  });

  for (final width in [673.0, 840.0, 1280.0]) {
    testWidgets('at $width sheets are centred dialogs', (tester) async {
      await pumpPage(tester, size: Size(width, 841));
      for (final open in [openActions, openList]) {
        await open(tester);
        final rect = tester.getRect(_surface);
        expect(rect.center.dx, width / 2);
        expect(rect.width, 480);
        expect(rect.height, open == openList ? 560 : lessThan(300));
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(_content, findsNothing);
      }
    });
  }

  for (final (setting, features) in const [
    ('animations are off', FakeAccessibilityFeatures(disableAnimations: true)),
    ('motion is reduced', FakeAccessibilityFeatures(reduceMotion: true)),
  ]) {
    testWidgets('when $setting a sheet does not slide', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pumpPage(tester);
      showObbySheet<void>(
        page,
        child: const SizedBox(key: ValueKey('content'), height: 200),
      ).ignore();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final early = top(tester);
      await tester.pumpAndSettle();
      expect(top(tester), early);
    });
  }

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
