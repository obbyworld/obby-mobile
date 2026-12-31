import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/composer/composer.dart';

import 'composer_fixture.dart';

const _phones = TargetPlatformVariant({.android, .iOS});
const _iOS = TargetPlatformVariant({.iOS});

void main() {
  group('the keyboard of the system', () {
    testWidgets('is never corrected by us', variant: _phones, (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      tester.testTextInput.log.clear();
      await it.keyboardSays('h', composing: const TextRange(start: 0, end: 1));
      await it.keyboardSays(
        'helo',
        composing: const TextRange(start: 0, end: 4),
      );
      // Autocorrect replaces the word and ends it at once.
      await it.keyboardSays('hello ');
      // Dictation replaces all of the text, also what it said before.
      await it.keyboardSays('Hello there, how are you?');
      // A swiped word in the middle.
      await it.keyboardSays(
        'Hello out there, how are you?',
        caret: 9,
        composing: const TextRange(start: 6, end: 9),
      );
      expect(it.text, 'Hello out there, how are you?');
      expect(it.value.composing, const TextRange(start: 6, end: 9));
      expect(
        tester.testTextInput.log.map((call) => call.method),
        isNot(contains('TextInput.setEditingState')),
      );
    });

    testWidgets('keeps its help and gets a new line key', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      final setup = tester.testTextInput.setClientArgs!;
      expect(setup['autocorrect'], isTrue);
      expect(setup['enableSuggestions'], isTrue);
      expect(setup['inputAction'], 'TextInputAction.newline');
      expect((setup['inputType'] as Map)['name'], 'TextInputType.multiline');
      expect(setup['textCapitalization'], 'TextCapitalization.sentences');
    });

    testWidgets('is all that a screen reader calls a text field', (
      tester,
    ) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      final field = find.byType(TextField);
      expect(tester.getSemantics(field).rect.size, tester.getSize(field));
    });

    testWidgets('stays open when we send', variant: _phones, (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('one', composing: const .new(start: 0, end: 3));
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.sent.single.text, 'one');
      expect(
        it.value,
        TextEditingValue.empty.copyWith(
          selection: const TextSelection.collapsed(offset: 0),
        ),
      );
      expect(tester.testTextInput.isVisible, isTrue);
      await it.keyboardSays('two');
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.sent.last.text, 'two');
    });

    testWidgets('sends with its own key when lines are off', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.set(Setting.multilineInput, false);
      await it.show();
      await it.focus();
      expect(
        tester.testTextInput.setClientArgs!['inputAction'],
        'TextInputAction.send',
      );
      await it.keyboardSays('hello');
      await tester.testTextInput.receiveAction(.send);
      await tester.pump();
      expect(it.sent.single.text, 'hello');
      expect(tester.testTextInput.isVisible, isTrue);
    });
  });

  group('Enter', () {
    testWidgets('sends on a real keyboard', variant: _phones, (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await tester.sendKeyEvent(.enter);
      await tester.pump();
      expect(it.sent.single.text, 'hello');
      expect(it.text, isEmpty);
      await tester.sendKeyEvent(.enter);
      expect(it.sent, hasLength(1), reason: 'nothing to send');
    });

    testWidgets('sends once while it is held down', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await tester.sendKeyDownEvent(.enter);
      await it.keyboardSays('more');
      await tester.sendKeyRepeatEvent(.enter);
      await tester.sendKeyUpEvent(.enter);
      expect(it.sent, hasLength(1));
      expect(it.text, 'more');
    });

    testWidgets('makes a line with Shift', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await tester.sendKeyDownEvent(.shiftLeft);
      final isTaken = await tester.sendKeyEvent(.enter);
      await tester.sendKeyUpEvent(.shiftLeft);
      expect(isTaken, isFalse, reason: 'the system makes the new line');
      expect(it.sent, isEmpty);
    });

    testWidgets('changes places with Shift and Enter by the setting', (
      tester,
    ) async {
      final it = await ComposerFixture.start(tester);
      await it.set(Setting.newLineOnShiftEnter, false);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      expect(await tester.sendKeyEvent(.enter), isFalse);
      expect(it.sent, isEmpty);
      await tester.sendKeyDownEvent(.shiftLeft);
      await tester.sendKeyEvent(.enter);
      await tester.sendKeyUpEvent(.shiftLeft);
      expect(it.sent.single.text, 'hello');
    });

    testWidgets('picks the characters of an input method', variant: _iOS, (
      tester,
    ) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('かん', composing: const .new(start: 0, end: 2));
      expect(await tester.sendKeyEvent(.enter), isFalse);
      expect(it.sent, isEmpty);
      await it.keyboardSays('漢');
      await tester.sendKeyEvent(.enter);
      expect(it.sent.single.text, '漢');
    });

    testWidgets('of the keyboard on an Android screen makes a line', (
      tester,
    ) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      final answer = await tester.binding.defaultBinaryMessenger
          .handlePlatformMessage(
            SystemChannels.keyEvent.name,
            SystemChannels.keyEvent.codec.encodeMessage({
              ...KeyEventSimulator.getKeyData(.enter, platform: 'android'),
              'scanCode': 0,
            }),
            null,
          );
      expect(SystemChannels.keyEvent.codec.decodeMessage(answer), {
        'handled': false,
      });
      expect(it.sent, isEmpty);
    });
  });

  testWidgets('grows to five lines and then scrolls', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show();
    await it.focus();
    final heights = <double>[];
    for (var lines = 1; lines <= 7; lines++) {
      await it.keyboardSays(List.filled(lines, 'line').join('\n'));
      heights.add(tester.getSize(it.field).height);
    }
    expect(heights.first, greaterThanOrEqualTo(48));
    for (var i = 1; i < 5; i++) {
      expect(heights[i], greaterThan(heights[i - 1]));
    }
    expect(heights.sublist(4).toSet(), hasLength(1));
  });

  testWidgets('stays inside a landscape phone with the keyboard open', (
    tester,
  ) async {
    final it = await ComposerFixture.start(tester);
    // What a chat's header leaves of the screen.
    await it.show(size: const Size(800, 304), keyboard: 200, textScale: 2);
    it.answering.value = messageOf('bob', 'a question');
    await tester.pump();
    await it.keyboardSays('a\nb\nc\nd\ne\nf');
    expect(tester.getRect(it.field).height, greaterThanOrEqualTo(48));
    expect(tester.getRect(it.field).bottom, lessThanOrEqualTo(104));
  });

  testWidgets('a reply leaves room for a message in landscape', (tester) async {
    final it = await ComposerFixture.start(tester);
    // A phone of 360 without its header and with a keyboard of 180.
    const size = Size(800, 304);
    await it.show(size: size);
    it.answering.value = messageOf('bob', 'a question');
    await tester.pump();
    await it.keyboardSays('hel');
    final before = tester.getRect(it.field);
    await it.show(size: size, keyboard: 180);
    expect(find.text('a question'), findsOne);
    expect(tester.getRect(find.byType(Composer)).top, greaterThan(50));
    expect(tester.getRect(it.field).left, greaterThan(before.left));
    expect(tester.testTextInput.isVisible, isTrue);
    await it.keyboardSays('hello');
    expect(it.text, 'hello');
    await tester.tap(find.byTooltip('Cancel reply'));
    await tester.pump();
    expect(find.text('a question'), findsNothing);
  });

  group('the draft', () {
    testWidgets('stays with its own chat', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('for the garden');
      await it.show(chat: 'bob');
      expect(it.text, isEmpty);
      await it.focus();
      await it.keyboardSays('for bob');
      await it.show();
      expect(it.text, 'for the garden');
      expect(it.value.selection.extentOffset, it.text.length);
      await it.show(chat: 'bob');
      expect(it.text, 'for bob');
    });

    testWidgets('is kept when the app goes away', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('half a tho');
      tester.binding.handleAppLifecycleStateChanged(.inactive);
      expect(it.drafts.read(server, '#garden').text, 'half a tho');
      tester.binding.handleAppLifecycleStateChanged(.resumed);
    });

    testWidgets('is gone once it is sent', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await tester.pump(const Duration(seconds: 2));
      expect(it.drafts.read(server, '#garden').text, 'hello');
      await tester.tap(it.sendButton);
      expect(it.drafts.read(server, '#garden').text, isEmpty);
    });

    /// What a restart would find.
    Future<String> onDisk(ComposerFixture it, String chat) async {
      await it.hearFromEngine();
      return it.values
          .of(Setting.draft, server: server, chat: it.session.fold(chat))
          .value
          .text;
    }

    testWidgets('reaches the disk where the engine allows it', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await tester.pump(const Duration(seconds: 2));
      expect(await onDisk(it, '#garden'), 'hello');
      await it.keyboardSays('hello there');
      await it.show(chat: 'bob');
      expect(await onDisk(it, '#garden'), 'hello there');
    });

    testWidgets('leaves the disk when the chat gets encrypted', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show(chat: 'bob');
      await it.focus();
      await it.keyboardSays('hello');
      await tester.pump(const Duration(seconds: 2));
      expect(await onDisk(it, 'bob'), 'hello');
      it.isKept = false;
      await it.tell(
        const ObbyEventEncryptionChanged(
          nick: 'Bob',
          state: EncryptionStateNegotiating(),
        ),
      );
      expect(await onDisk(it, 'bob'), isEmpty);
      expect(it.drafts.read(server, 'bob').text, 'hello');
      await it.show();
      await it.show(chat: 'bob');
      expect(await onDisk(it, 'bob'), isEmpty);
      expect(it.text, 'hello');
    });

    testWidgets('leaves the disk when nothing is to be kept', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await tester.pump(const Duration(seconds: 2));
      expect(await onDisk(it, '#garden'), 'hello');
      await it.set(Setting.keepHistory, false);
      expect(await onDisk(it, '#garden'), isEmpty);
      expect(it.text, 'hello');
    });

    testWidgets('never takes a password to the disk', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      for (final text in ['/oper ada hunter2', ' /x', 'identify hunter2']) {
        await it.keyboardSays('hello');
        await tester.pump(const Duration(seconds: 2));
        expect(await onDisk(it, '#garden'), 'hello');
        await it.keyboardSays(text);
        await tester.pump(const Duration(seconds: 2));
        expect(await onDisk(it, '#garden'), isEmpty, reason: text);
        expect(it.drafts.read(server, '#garden').text, text);
      }
    });

    testWidgets('of a forgotten server is gone', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      it.drafts.forgetServer(server);
      unawaited(it.values.forgetServer(server));
      await tester.pumpWidget(const SizedBox());
      expect(await onDisk(it, '#garden'), isEmpty);
      expect(it.drafts.read(server, '#garden').isEmpty, isTrue);
    });

    testWidgets('follows a person with a new nick', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show(chat: 'bob');
      await it.focus();
      await it.keyboardSays('hi');
      await it.rename('Bob', 'robert');
      await it.show(chat: 'robert');
      expect(it.text, 'hi');
      expect(it.drafts.read(server, 'bob').isEmpty, isTrue);
    });
  });

  testWidgets('a message that failed stays in the chat', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show(chat: 'bob');
    await it.focus();
    for (final reason in const [
      SendFailureWithheld(reason: .notReady),
      SendFailureWithheld(reason: .unconfirmed),
      SendFailureDisconnected(),
    ]) {
      await it.keyboardSays('a secret');
      await tester.tap(it.sendButton);
      await it.keyboardSays('and more');
      await it.tell(ObbyEventSendFailed(id: it.sent.last.id, reason: reason));
      expect(it.text, 'and more');
    }
  });

  testWidgets('the keyboard learns and corrects no command', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show();
    await it.focus();
    List<Object?> help() => [
      for (final key in [
        'autocorrect',
        'enableSuggestions',
        'enableIMEPersonalizedLearning',
      ])
        tester.testTextInput.setClientArgs![key],
    ];
    expect(help(), [true, true, true]);
    await it.keyboardSays('/');
    await tester.pump();
    expect(help(), [false, false, false]);
    expect(tester.testTextInput.isVisible, isTrue);
    await it.keyboardSays('/oper ada hunter2');
    expect(it.text, '/oper ada hunter2');
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(help(), [true, true, true]);
    await it.show(chat: 'NickServ');
    await it.focus();
    expect(help(), [false, false, false]);
  });

  group('a reply', () {
    testWidgets('shows who said what, and goes out once', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      it.answering.value = messageOf('bob', 'water \u0002the\u0002 plants');
      await tester.pump();
      expect(find.textContaining('water the plants'), findsOne);
      expect(tester.testTextInput.isVisible, isTrue);
      await it.keyboardSays('done');
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.sent.single.replyTo, 'm1');
      expect(find.textContaining('water the plants'), findsNothing);
      await it.keyboardSays('next');
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.sent.last.replyTo, isNull);
    });

    testWidgets('is cancelled with the button or with Escape', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      it.answering.value = messageOf('bob', 'hi');
      await tester.pump();
      await tester.tap(find.byTooltip('Cancel reply'));
      expect(it.answering.value, isNull);
      expect(tester.testTextInput.isVisible, isTrue);
      it.answering.value = messageOf('bob', 'hi');
      await tester.pump();
      await tester.sendKeyEvent(.escape);
      expect(it.answering.value, isNull);
    });
  });

  testWidgets('writes from the right for a right to left text', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show();
    await it.focus();
    await it.keyboardSays('שלום');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).textDirection,
      TextDirection.rtl,
    );
  });
}
