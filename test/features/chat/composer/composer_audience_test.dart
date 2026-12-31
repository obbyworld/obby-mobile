import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import 'composer_fixture.dart';

void main() {
  final whisper = messageOf(
    'bob',
    'psst',
    context: '#garden',
    recipient: 'ada',
  );

  group('a private answer', () {
    /// Writes one, and leaves the chat with it.
    Future<ComposerFixture> write(
      WidgetTester tester,
      ChatMessage message,
    ) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      it.answering.value = message;
      await tester.pump();
      await it.keyboardSays('only for bob');
      await it.leave();
      it.answering.value = null;
      return it;
    }

    Future<CommandSend> send(ComposerFixture it, WidgetTester tester) async {
      await tester.tap(it.sendButton);
      await tester.pump();
      return it.sent.single;
    }

    testWidgets('stays private when its message is gone', (tester) async {
      final it = await write(tester, whisper);
      await it.show();
      while (it.drafts.read(server, '#garden').answered!.msgid != null) {
        await it.hearFromEngine();
      }
      expect(find.text('Whisper to bob'), findsOne);
      expect(it.text, 'only for bob');
      final CommandSend(:target, :context, :replyTo) = await send(it, tester);
      expect((target, context, replyTo), ('bob', '#garden', null));
      expect(find.text('Whisper to bob'), findsNothing);
    });

    testWidgets('stays private until its message is found', (tester) async {
      final it = await write(tester, whisper);
      await it.show();
      expect(find.text('Whisper to bob'), findsOne);
      final CommandSend(:target, :context) = await send(it, tester);
      expect((target, context), ('bob', '#garden'));
    });

    testWidgets('stays private without a message id', (tester) async {
      final it = await write(
        tester,
        messageOf('bob', 'ban?', recipient: '@#garden', msgid: null),
      );
      await it.show();
      await it.hearFromEngine();
      expect(find.byTooltip('Cancel reply'), findsOne);
      expect((await send(it, tester)).target, '@#garden');
    });

    testWidgets('is for everybody once the reader says so', (tester) async {
      final it = await write(tester, whisper);
      await it.show();
      await it.hearFromEngine();
      await tester.tap(find.byTooltip('Cancel reply'));
      await tester.pump();
      expect(find.text('Whisper to bob'), findsNothing);
      final CommandSend(:target, :context) = await send(it, tester);
      expect((target, context), ('#garden', null));
    });

    for (final isOpen in [true, false]) {
      testWidgets('follows the person, open: $isOpen', (tester) async {
        final it = await write(tester, whisper);
        if (isOpen) await it.show();
        await it.hearFromEngine();
        await it.rename('Bob', 'robert');
        if (!isOpen) await it.show();
        await it.hearFromEngine();
        expect(find.text('Whisper to robert'), findsOne);
        expect((await send(it, tester)).target, 'robert');
      });
    }
  });

  group('when a person takes the nick of another chat,', () {
    /// Leaves a draft for each.
    Future<ComposerFixture> write(
      WidgetTester tester, {
      String bob = '',
      String robert = '',
      bool isKept = true,
    }) async {
      final it = await ComposerFixture.start(tester)
        ..isKept = isKept;
      for (final (chat, text) in [('bob', bob), ('robert', robert)]) {
        await it.show(chat: chat);
        await it.focus();
        await it.keyboardSays(text);
        await it.hearFromEngine();
      }
      await it.show();
      return it;
    }

    for (final isOpen in [true, false]) {
      testWidgets('its draft leaves the disk when that chat is encrypted, '
          'open: $isOpen', (tester) async {
        final it = await write(tester, robert: 'old');
        String saved() => it.values
            .of(Setting.draft, server: server, chat: 'robert')
            .value
            .text;
        await it.hearFromEngine();
        expect(saved(), 'old');
        it.isKept = false;
        if (isOpen) {
          await it.show(chat: 'bob');
          await it.hearFromEngine();
        }
        await it.rename('bob', 'robert');
        await it.show(chat: 'robert');
        await it.hearFromEngine();
        expect(it.text, 'old');
        expect(saved(), isEmpty);
      });
    }

    for (final isKept in [true, false]) {
      group('kept: $isKept,', () {
        testWidgets('its draft stays', (tester) async {
          final it = await write(tester, robert: 'old', isKept: isKept);
          await it.show(chat: 'bob');
          await it.hearFromEngine();
          await it.rename('bob', 'robert');
          await it.show(chat: 'robert');
          expect(it.text, 'old');
        });

        testWidgets('nobody gets a draft of somebody else', (tester) async {
          final it = await write(tester, bob: 'for him', isKept: isKept);
          await it.rename('bob', 'robert');
          expect(it.drafts.read(server, 'bob').isEmpty, isTrue);
          await it.show(chat: 'robert');
          expect(it.text, 'for him');
        });

        testWidgets('both drafts stay', (tester) async {
          final it = await write(
            tester,
            bob: 'old',
            robert: 'new',
            isKept: isKept,
          );
          await it.rename('bob', 'robert');
          expect(it.drafts.read(server, 'bob').isEmpty, isTrue);
          await it.show(chat: 'robert');
          expect(it.text, 'old\nnew');
        });

        for (final (open, closed) in [('bob', 'robert'), ('robert', 'bob')]) {
          testWidgets('what we type to $open comes last', (tester) async {
            final it = await write(
              tester,
              bob: closed == 'bob' ? 'old' : '',
              robert: closed == 'robert' ? 'old' : '',
              isKept: isKept,
            );
            await it.show(chat: open);
            await it.focus();
            await it.keyboardSays('typing', caret: 3);
            await it.rename('bob', 'robert');
            expect(it.text, 'old\ntyping');
            expect(it.value.selection.extentOffset, 7);
            await it.show(chat: 'robert');
            expect(it.text, 'old\ntyping');
          });
        }
      });
    }
  });
}
