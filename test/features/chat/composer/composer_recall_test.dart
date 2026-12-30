import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';

import 'composer_fixture.dart';

Future<ComposerFixture> _start(
  WidgetTester tester, {
  String chat = '#garden',
  List<String> sent = const ['one', 'two\nlines', '/away'],
}) async {
  final it = await ComposerFixture.start(tester);
  await it.know(targets: [targetOf('#garden'), targetOf('#music')]);
  await it.show(chat: chat);
  await it.focus();
  for (final text in sent) {
    await it.keyboardSays(text);
    await tester.tap(it.sendButton);
    await tester.pump();
  }
  return it;
}

Finder get _button => find.byTooltip('Write a sent message again');

void main() {
  testWidgets('goes back with the arrow and forward again', (tester) async {
    final it = await _start(tester);
    final seen = <String>[];
    for (final key in <LogicalKeyboardKey>[
      .arrowDown,
      .arrowUp,
      .arrowUp,
      .arrowUp,
      .arrowUp,
      .arrowDown,
      .arrowDown,
      .arrowDown,
    ]) {
      await tester.sendKeyEvent(key);
      seen.add(it.text);
    }
    expect(seen, [
      '',
      '/away',
      'two\nlines',
      'one',
      'one',
      'two\nlines',
      '/away',
      '',
    ]);
  });

  testWidgets('leaves the arrows alone in a text we write', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('new');
    await tester.sendKeyEvent(.arrowUp);
    expect(it.text, 'new');
    await it.keyboardSays('');
    await tester.sendKeyEvent(.arrowUp);
    await tester.sendKeyEvent(.arrowUp);
    await it.keyboardSays('two\nlines more');
    await tester.sendKeyEvent(.arrowUp);
    expect(it.text, 'two\nlines more');
  });

  testWidgets('offers them to a thumb', (tester) async {
    final it = await _start(tester);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await tester.tap(_button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('one'));
    await tester.pump();
    expect(it.text, 'one');
    expect(find.text('/away'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.sent.last.text, 'one');
  });

  testWidgets('still completes after the list was closed', (tester) async {
    final it = await _start(tester);
    await tester.tap(_button);
    await tester.pump();
    expect(find.text('one'), findsOne);
    await tester.sendKeyEvent(.escape);
    await tester.pump();
    expect(find.text('one'), findsNothing);
    await it.keyboardSays('/jo');
    expect(find.text('/join'), findsOne);
  });

  testWidgets('belongs to the chat and outlives the field', (tester) async {
    final it = await _start(tester);
    await it.show(chat: '#music');
    expect(_button, findsNothing);
    await it.show();
    await it.focus();
    await tester.sendKeyEvent(.arrowUp);
    expect(it.text, '/away');
  });

  testWidgets('keeps no text twice in a row', (tester) async {
    final it = await _start(tester, sent: ['one', 'two', 'two']);
    await tester.sendKeyEvent(.arrowUp);
    await tester.sendKeyEvent(.arrowUp);
    expect(it.text, 'one');
  });

  testWidgets('never keeps a password', (tester) async {
    await _start(tester, sent: ['/oper ada x', 'identify x', '/join #a key']);
    expect(_button, findsNothing);
  });

  testWidgets('never keeps what a service was told', (tester) async {
    final it = await _start(tester, chat: 'NickServ', sent: ['set mail a@b']);
    expect(it.commands.last, isA<CommandSend>());
    expect(_button, findsNothing);
  });
}
