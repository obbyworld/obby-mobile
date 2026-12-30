import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import 'composer_fixture.dart';

const _phones = TargetPlatformVariant({.android, .iOS});

/// The shown names, the one next to the field first.
List<String> _shown(WidgetTester tester, List<String> names) => [
  for (final name in names)
    if (find.text(name).hitTestable().evaluate().isNotEmpty) name,
]..sort((a, b) => _top(tester, b).compareTo(_top(tester, a)));

double _top(WidgetTester tester, String name) =>
    tester.getTopLeft(find.text(name)).dy;

Future<ComposerFixture> _start(
  WidgetTester tester, {
  String chat = '#garden',
}) async {
  final it = await ComposerFixture.start(tester);
  it.members = [
    for (final nick in ['ada', 'alice', 'bob', 'mallory', 'the_al'])
      memberOf(nick, displayName: nick == 'bob' ? 'Uncle Alan' : null),
  ];
  await it.know(
    targets: [
      targetOf('#garden'),
      targetOf('#dev-garden'),
      targetOf('#music'),
      targetOf('bob'),
    ],
    commands: ['JOIN', 'TOPIC'],
  );
  await it.show(chat: chat);
  await it.focus();
  return it;
}

void main() {
  group('a nick', () {
    testWidgets('comes by its start, then by a word inside', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('@al');
      await it.hearFromEngine();
      expect(_shown(tester, ['alice', 'the_al', 'bob', 'mallory', 'ada']), [
        'alice',
        'bob',
        'the_al',
      ]);
      expect(find.text('Uncle Alan'), findsOne);
    });

    testWidgets('leaves us out', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('@');
      await it.hearFromEngine();
      expect(find.text('ada'), findsNothing);
      expect(find.text('mallory'), findsOne);
    });

    testWidgets('addresses somebody at the start', variant: _phones, (
      tester,
    ) async {
      final it = await _start(tester);
      await it.keyboardSays('@al', composing: const .new(start: 1, end: 3));
      await it.hearFromEngine();
      await tester.tap(find.text('alice'));
      await tester.pump();
      expect(it.text, 'alice: ');
      expect(it.value.composing, TextRange.empty);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.text('alice'), findsNothing);
      await it.keyboardSays('alice: hi');
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.sent.single.text, 'alice: hi');
    });

    testWidgets('fits into the middle of a text', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('ask @bo about it', caret: 7);
      await it.hearFromEngine();
      await tester.tap(find.text('bob'));
      await tester.pump();
      expect(it.text, 'ask bob about it');
      expect(it.value.selection, const TextSelection.collapsed(offset: 8));
    });

    testWidgets('is the other person in a private chat', (tester) async {
      final it = await _start(tester, chat: 'bob');
      await it.keyboardSays('@');
      await tester.pump();
      expect(find.text('bob'), findsOne);
      expect(find.text('alice'), findsNothing);
    });
  });

  group('the keyboard', () {
    testWidgets('moves, accepts and never sends', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('@al');
      await it.hearFromEngine();
      await tester.sendKeyEvent(.arrowUp);
      await tester.sendKeyEvent(.enter);
      await tester.pump();
      expect(it.text, 'bob: ');
      expect(it.sent, isEmpty);

      await it.keyboardSays('bob: @al');
      await it.hearFromEngine();
      await tester.sendKeyEvent(.arrowDown);
      await tester.sendKeyEvent(.tab);
      await tester.pump();
      expect(it.text, 'bob: the_al ');
    });

    testWidgets('closes the list with Escape until the next word', (
      tester,
    ) async {
      final it = await _start(tester);
      await it.keyboardSays('@al');
      await it.hearFromEngine();
      await tester.sendKeyEvent(.escape);
      await tester.pump();
      expect(find.text('alice'), findsNothing);
      await it.keyboardSays('@ali');
      expect(find.text('alice'), findsNothing);
      await tester.sendKeyEvent(.enter);
      expect(it.sent.single.text, '@ali');
      await tester.pump();
      await it.keyboardSays('hey @ali');
      await it.hearFromEngine();
      expect(find.text('alice'), findsOne);
    });

    testWidgets('completes a nick without @ with Tab', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('al');
      expect(find.text('alice'), findsNothing);
      await tester.sendKeyEvent(.tab);
      await it.hearFromEngine();
      expect(find.text('alice'), findsOne);
      await tester.sendKeyEvent(.tab);
      await tester.pump();
      expect(it.text, 'alice: ');
    });

    testWidgets('leaves with Tab when there is no nick', (tester) async {
      final it = await _start(tester);
      expect(await tester.sendKeyEvent(.tab), isFalse);
      expect(it.text, isEmpty);
    });

    testWidgets('on the screen makes a line while the list is open', (
      tester,
    ) async {
      final it = await _start(tester);
      await it.keyboardSays('@al');
      await it.hearFromEngine();
      await it.keyboardSays('@al\n');
      expect(it.text, '@al\n');
      expect(find.text('alice'), findsNothing);
    });

    testWidgets('scrolls to the one it chose', (tester) async {
      final it = await _start(tester);
      it.members = [for (var i = 10; i < 60; i++) memberOf('guest$i')];
      await it.keyboardSays('@');
      await it.hearFromEngine();
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyEvent(.arrowUp);
      }
      await tester.pump();
      expect(find.text('guest30').hitTestable(), findsOne);
      for (var i = 0; i < 21; i++) {
        await tester.sendKeyEvent(.arrowDown);
      }
      await tester.pump();
      expect(find.text('guest59').hitTestable(), findsOne);
    });

    testWidgets('starts at the best one again with the next letter', (
      tester,
    ) async {
      final it = await _start(tester);
      it.members = [for (var i = 10; i < 60; i++) memberOf('guest$i')];
      await it.keyboardSays('@');
      await it.hearFromEngine();
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pump();
      expect(find.text('guest10').hitTestable(), findsNothing);
      await it.keyboardSays('@g');
      expect(find.text('guest10').hitTestable(), findsOne);
    });
  });

  testWidgets('completes a channel', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('see #ga');
    expect(_shown(tester, ['#garden', '#dev-garden', '#music']), [
      '#garden',
      '#dev-garden',
    ]);
    await tester.tap(find.text('#dev-garden'));
    await tester.pump();
    expect(it.text, 'see #dev-garden ');
    await it.keyboardSays('see #music');
    expect(find.text('#music'), findsNothing, reason: 'nothing is missing');
  });

  testWidgets('knows a channel by the characters of the server', (
    tester,
  ) async {
    final it = await _start(tester);
    await it.set(Setting.channelPrefixes, '+', server: server);
    await it.know(targets: [targetOf('+plus')]);
    await it.keyboardSays('+1');
    expect(find.text('+plus'), findsNothing);
    await it.keyboardSays('+p');
    expect(find.text('+plus'), findsNothing, reason: 'the engine calls it one');
  });

  group('a command', () {
    testWidgets('is ours or of the server', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('/jo');
      expect(find.text('/join'), findsOne);
      expect(find.text('Join a channel'), findsOne);
      await it.keyboardSays('/top');
      expect(find.text('/topic'), findsOne);
      await tester.sendKeyEvent(.tab);
      expect(it.text, '/topic ');
    });

    testWidgets('that is complete lets Enter run it', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('/away');
      await tester.sendKeyEvent(.enter);
      expect(it.commands.last, isA<CommandSetAway>());
      expect(it.text, isEmpty);
    });

    testWidgets('comes only at the start', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('and /jo');
      expect(find.text('/join'), findsNothing);
      await it.keyboardSays('//jo');
      expect(find.text('/join'), findsNothing);
      await it.keyboardSays('/join #x');
      expect(find.text('/join'), findsNothing);
    });

    testWidgets('has a whisper only in a channel', (tester) async {
      final it = await _start(tester, chat: 'bob');
      await it.keyboardSays('/w');
      expect(find.text('/whisper'), findsNothing);
      await it.show();
      await it.focus();
      await it.keyboardSays('/w');
      expect(find.text('/whisper'), findsOne);
      await it.know(canReply: false);
      await it.keyboardSays('/wh');
      expect(find.text('/whisper'), findsNothing);
    });
  });

  group('an emoji', () {
    testWidgets('comes by its name and is remembered', (tester) async {
      final it = await _start(tester);
      await it.keyboardSays('hot (:fire');
      await tester.tap(find.text('🔥'));
      await tester.pump();
      expect(it.text, 'hot (🔥 ');
      expect(it.values.of(Setting.recentEmojis).value, ['🔥']);
    });

    testWidgets('has the tone of the reader', (tester) async {
      final it = await _start(tester);
      await it.set(Setting.emojiTone, 5);
      await it.keyboardSays(':thumbsup');
      expect(find.text('👍🏿'), findsOne);
    });

    testWidgets('does not come for a time, an address or a face', (
      tester,
    ) async {
      final it = await _start(tester);
      for (final text in [
        'at 12:30',
        'at :30',
        'http://fire',
        ':D',
        'a:fire',
      ]) {
        await it.keyboardSays(text);
        expect(find.byType(ListView), findsNothing, reason: text);
      }
    });
  });

  testWidgets('shows nothing over a field we left', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('/jo');
    expect(find.text('/join'), findsOne);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(find.text('/join'), findsNothing);
  });

  testWidgets('has rows for a thumb, inside the screen', (tester) async {
    final it = await _start(tester);
    await it.show(size: const Size(800, 360), keyboard: 200, textScale: 2);
    await it.focus();
    await it.keyboardSays('/');
    final list = find.byType(ListView);
    expect(tester.getRect(list).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(list).bottom, tester.getRect(it.field).top - 4);
    expect(tester.widget<ListView>(list).itemExtent, greaterThanOrEqualTo(48));
    expect(tester.getRect(list).height, greaterThanOrEqualTo(48));
  });

  testWidgets('finds one of 5,000 people within a frame', (tester) async {
    final it = await _start(tester);
    it.members = [
      for (var i = 0; i < 5000; i++)
        memberOf('person_$i', displayName: 'Somebody number $i'),
    ];
    final field = tester.widget<TextField>(it.field).controller!;
    void write(String text) => field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    write('@');
    await it.hearFromEngine();
    for (final text in ['@person', '@4999', '@number', '@nobody']) {
      // Other programs take their time too, so the best try counts.
      var best = const Duration(days: 1);
      for (var i = 0; i < 10; i++) {
        write('');
        final watch = Stopwatch()..start();
        write(text);
        if (watch.elapsed < best) best = watch.elapsed;
      }
      expect(best, lessThan(const Duration(milliseconds: 16)), reason: text);
    }
    write('@4999');
    await tester.pump();
    expect(find.text('person_4999'), findsOne);
  });
}
