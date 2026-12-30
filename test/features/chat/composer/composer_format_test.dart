import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import 'composer_fixture.dart';

Future<ComposerFixture> _start(WidgetTester tester, {Size? size}) async {
  final it = await ComposerFixture.start(tester);
  await it.show(size: size ?? const Size(360, 640));
  await it.focus();
  return it;
}

extension on ComposerFixture {
  Future<void> select(WidgetTester tester, int start, int end) async {
    tester.testTextInput.updateEditingValue(
      value.copyWith(
        selection: TextSelection(baseOffset: start, extentOffset: end),
      ),
    );
    await tester.pump();
  }
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey held,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(held);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(held);
  await tester.pump();
}

void main() {
  testWidgets(
    'the keys of the system format the selection',
    variant: const TargetPlatformVariant({.android, .iOS}),
    (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('one two');
      await it.select(tester, 4, 7);
      final held = defaultTargetPlatform == TargetPlatform.iOS
          ? LogicalKeyboardKey.meta
          : LogicalKeyboardKey.control;
      await _press(tester, held, .keyB);
      await _press(tester, held, .keyI);
      await _press(tester, held, .keyU);
      await _press(tester, held, .keyU);
      await tester.tap(it.sendButton);
      expect(it.sent.single.text, 'one \x02\x1dtwo\x0f');
    },
  );

  testWidgets('the menu of a selection leads to every format', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('one two');
    await tester.longPressAt(
      tester.getTopLeft(find.text('one two')) + const Offset(10, 10),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Format'));
    await tester.pumpAndSettle();
    for (final name in ['Bold', 'Strikethrough', 'Color 4']) {
      await tester.tap(find.byTooltip(name));
      await tester.pumpAndSettle();
    }
    await tester.tapAt(const Offset(180, 10));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.sent.single.text, contains('\x0304\x02\x1e'));
    await tester.sendKeyEvent(.arrowUp);
    await tester.pump();
    await tester.tap(it.sendButton);
    expect(it.sent.last.text, it.sent.first.text);
  });

  testWidgets('a format stays with the draft', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('one two');
    await it.select(tester, 0, 3);
    await _press(tester, .control, .keyB);
    await it.show(chat: 'bob');
    await it.show();
    expect(it.text, 'one two');
    await tester.tap(it.sendButton);
    expect(it.sent.single.text, '\x02one\x0f two');
  });

  testWidgets('a format never turns a command into a message', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('/oper ada hunter2');
    await it.select(tester, 0, 9);
    await _press(tester, .control, .keyB);
    await it.show(chat: 'bob');
    await it.show();
    expect(it.drafts.read(server, '#garden').text, contains('hunter2'));
    expect(
      it.values
          .of(Setting.draft, server: server, chat: it.session.fold('#garden'))
          .value
          .text,
      isEmpty,
    );
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.sent, isEmpty);
    expect(it.text, isEmpty);
    expect(find.byTooltip('Write a sent message again'), findsNothing);
  });

  group('the emoji button', () {
    final button = find.byTooltip('Add an emoji');

    testWidgets('puts one where the caret is', (tester) async {
      final it = await _start(tester, size: const Size(900, 700));
      await it.keyboardSays('one two');
      await it.select(tester, 3, 3);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('😀'));
      await tester.pumpAndSettle();
      expect(it.text, 'one😀 two');
      expect(it.value.selection.end, 5);
      expect(tester.testTextInput.isVisible, isTrue);
    });

    testWidgets('comes to a small window with a mouse', (tester) async {
      await _start(tester);
      expect(button, findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      expect(button, findsOne);
      await mouse.removePointer();
      await tester.pump();
      expect(button, findsNothing);
    });
  });
}
