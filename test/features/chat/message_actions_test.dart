import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_picker.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/channels.dart';
import '../../../tool/demo/messages.dart';

const _nothing = Abilities(
  reply: false,
  react: false,
  unreact: false,
  delete: false,
);

void main() {
  late List<Command> sent;
  late List<ChatMessage> replies;
  late List<String> copied;
  late bool systemSaysSo;
  late ValueNotifier<List<String>> recent;

  setUp(() {
    sent = [];
    replies = [];
    copied = [];
    systemSaysSo = false;
    recent = ValueNotifier(const []);
  });

  Future<void> show(
    WidgetTester tester,
    ChatMessage message, {
    Abilities can = demoAbilities,
    Allowed mayDeleteOthers = .no,
    Size size = const Size(360, 800),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call case MethodCall(
          method: 'Clipboard.setData',
          arguments: {'text': final String text},
        )) {
          copied.add(text);
        }
        return null;
      },
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      privacyChannel,
      (_) async => systemSaysSo,
    );
    final scope = demoScope(
      people: demoPeople,
      can: can,
      summary: sampleTarget('#general', mayDeleteOthers: mayDeleteOthers),
      send: sent.add,
      onReply: replies.add,
      recentEmoji: recent,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: ListView(
            children: [
              for (final line in linesOf(
                demoSaved([message]),
                fold: scope.fold,
                hides: (_) => false,
              ))
                ChatRow(line, scope: scope),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> hold(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MessageText)),
    );
    await tester.pump(const Duration(milliseconds: 420));
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String action) async {
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  final theirs = demoMessage('ada', 'see https://example.org', msgid: 'a');
  final ours = demoMessage('Maya', 'oops', msgid: 'b', own: true);

  group('holding a message', () {
    testWidgets('offers a reply', (tester) async {
      await show(tester, theirs);
      await hold(tester);
      await choose(tester, 'Reply');
      expect(replies, [theirs]);
    });

    testWidgets('says when it was written', (tester) async {
      await show(tester, theirs);
      await hold(tester);
      expect(find.textContaining('March 14, 2026, 9:30'), findsOne);
    });

    testWidgets('copies the words without colours, and the link', (
      tester,
    ) async {
      await show(
        tester,
        demoMessage('ada', '\x0304**red**\x0f https://example.org/x?a=1\nend'),
      );
      await hold(tester);
      await choose(tester, 'Copy');
      await tester.pumpAndSettle();
      expect(find.text('Copied'), findsOne);
      await hold(tester);
      await choose(tester, 'Copy link');
      expect(copied, [
        '**red** https://example.org/x?a=1\nend',
        'https://example.org/x?a=1',
      ]);
    });

    testWidgets('leaves it to the system to say that it copied', (
      tester,
    ) async {
      systemSaysSo = true;
      await show(tester, theirs);
      await hold(tester);
      await choose(tester, 'Copy');
      await tester.pumpAndSettle();
      expect(copied, [theirs.text]);
      expect(find.text('Copied'), findsNothing);
    });

    testWidgets('deletes only our own, after a question', (tester) async {
      await show(tester, theirs);
      await hold(tester);
      expect(find.text('Delete'), findsNothing);
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();

      await show(tester, ours);
      await hold(tester);
      await choose(tester, 'Delete');
      await choose(tester, 'Cancel');
      expect(sent, isEmpty);
      await hold(tester);
      await choose(tester, 'Delete');
      await choose(tester, 'Delete');
      final command = sent.single as CommandRedactMessage;
      expect((command.target, command.msgid), ('#general', 'b'));
    });

    testWidgets('deletes what others said where we may', (tester) async {
      await show(tester, theirs, mayDeleteOthers: .unknown);
      await hold(tester);
      await choose(tester, 'Delete');
      await choose(tester, 'Delete');
      final command = sent.single as CommandRedactMessage;
      expect(command.msgid, theirs.msgid);
    });

    testWidgets('for less than the time opens nothing', (tester) async {
      await show(tester, theirs);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(MessageText)),
      );
      await tester.pump(const Duration(milliseconds: 380));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Reply'), findsNothing);
    });

    testWidgets('does nothing to a deleted one', (tester) async {
      await show(
        tester,
        demoMessage(
          'ada',
          'x',
          msgid: 'a',
          redacted: const Redaction(by: 'ada'),
        ),
      );
      await tester.longPress(find.textContaining('Message deleted'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsNothing);
    });

    testWidgets('never copies what could not be decrypted', (tester) async {
      await show(
        tester,
        demoMessage(
          'ada',
          'ciphertext',
          encryption: const MessageEncryptionUnreadable(),
        ),
      );
      await tester.longPress(find.textContaining('Encrypted message'));
      await tester.pumpAndSettle();
      expect(find.text('View profile'), findsOne);
      expect(find.text('Copy'), findsNothing);
    });
  });

  testWidgets('copies what somebody wrote about an encrypted file', (
    tester,
  ) async {
    await show(
      tester,
      demoMessage(
        'ada',
        'My cat',
        encryption: const MessageEncryptionFile(
          file: EncryptedFile(
            url: 'https://files.example.test/a.obb',
            key: 'a',
            nonce: 'b',
            mime: 'image/png',
            name: 'cat.png',
            size: 1,
          ),
        ),
      ),
    );
    expect(find.textContaining('cat.png'), findsOne);
    await tester.longPress(find.textContaining('My cat'));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOne);
  });

  group('without', () {
    for (final (what, message, can) in [
      ('a message id', demoMessage('Maya', 'hi', own: true), demoAbilities),
      ('all of it on the server', ours, _nothing),
    ]) {
      testWidgets('$what there is only what works', (tester) async {
        await show(tester, message, can: can);
        await hold(tester);
        expect(find.text('Copy'), findsOne);
        expect(find.text('Reply'), findsNothing);
        expect(find.text('Delete'), findsNothing);
        expect(find.byTooltip('Pick an emoji'), findsNothing);
      });
    }

    testWidgets('deletions the rest works', (tester) async {
      await show(
        tester,
        ours,
        can: const Abilities(
          reply: true,
          react: true,
          unreact: false,
          delete: false,
        ),
      );
      await hold(tester);
      expect(find.text('Reply'), findsOne);
      expect(find.text('Delete'), findsNothing);
    });
  });

  testWidgets('a whisper gets no reaction, which everybody would see', (
    tester,
  ) async {
    await show(
      tester,
      demoMessage(
        'ada',
        'psst',
        msgid: 'a',
        context: '#general',
        recipient: 'Maya',
      ),
    );
    await hold(tester);
    expect(find.text('Reply'), findsOne);
    expect(find.byTooltip('Pick an emoji'), findsNothing);
  });

  group('a reaction', () {
    final reacted = demoMessage(
      'ada',
      'tea?',
      msgid: 'a',
      reactions: {
        '❤️': ['iris', 'MAYA'],
        '👍': [for (var i = 0; i < 25; i++) 'nick$i'],
      },
    );

    testWidgets('of ours is taken back by a tap, another is joined', (
      tester,
    ) async {
      await show(tester, reacted);
      await tester.tap(find.text('❤️ 2'));
      await tester.tap(find.text('👍 25'));
      final removed = sent.first as CommandRemoveReaction;
      final added = sent.last as CommandAddReaction;
      expect((removed.msgid, removed.emoji), ('a', '❤️'));
      expect((added.msgid, added.emoji), ('a', '👍'));
    });

    testWidgets('tells who chose it when it is held', (tester) async {
      await show(tester, reacted);
      await tester.longPress(find.text('👍 25'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('nick19 and 5 more'), findsOne);
      expect(find.text('Reply'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('is a button only where the server takes it', (tester) async {
      await show(tester, reacted, can: _nothing);
      await tester.tap(find.text('👍 25'));
      expect(sent, isEmpty);
    });

    testWidgets('stays where the server cannot take it back', (tester) async {
      await show(
        tester,
        reacted,
        can: const Abilities(
          reply: true,
          react: true,
          unreact: false,
          delete: true,
        ),
      );
      await tester.tap(find.text('❤️ 2'));
      expect(sent, isEmpty);
      await tester.tap(find.text('👍 25'));
      expect(sent, hasLength(1));
    });

    testWidgets('comes from the sheet, the last ones first', (tester) async {
      recent.value = const ['🦊'];
      await show(tester, theirs);
      await hold(tester);
      await tester.tap(find.text('👍'));
      await tester.pumpAndSettle();
      expect((sent.single as CommandAddReaction).emoji, '👍');
      expect(recent.value, ['👍', '🦊']);
    });

    testWidgets('comes from the picker', (tester) async {
      await show(tester, theirs);
      await hold(tester);
      await tester.tap(find.byTooltip('Pick an emoji'));
      await tester.pumpAndSettle();
      expect(find.byType(EmojiPicker), findsOne);
      await tester.tap(find.text('😀'));
      await tester.pumpAndSettle();
      expect((sent.single as CommandAddReaction).emoji, '😀');
      expect(find.byType(EmojiPicker), findsNothing);
    });

    testWidgets('joins the same emoji that is written another way', (
      tester,
    ) async {
      await show(
        tester,
        demoMessage(
          'ada',
          'tea?',
          msgid: 'a',
          reactions: const {
            '❤': ['Maya'],
          },
        ),
      );
      await hold(tester);
      await tester.tap(find.byTooltip('Remove reaction ❤️'));
      await tester.pumpAndSettle();
      expect((sent.single as CommandRemoveReaction).emoji, '❤');
    });

    testWidgets('that is long or one of many stays small', (tester) async {
      await show(
        tester,
        demoMessage(
          'ada',
          'x',
          msgid: 'a',
          reactions: {
            for (var i = 0; i < 300; i++) '$i${'word' * 500}': ['a'],
          },
        ),
        size: const Size(320, 700),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('word'), findsExactly(20));
    });
  });

  group('a mouse', () {
    Future<TestGesture> hover(WidgetTester tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(MessageText)));
      await tester.pumpAndSettle();
      return mouse;
    }

    testWidgets('gets a bar on the message below it', (tester) async {
      await show(tester, theirs, size: const Size(1180, 820));
      expect(find.byTooltip('Reply'), findsNothing);
      final mouse = await hover(tester);
      await tester.tap(find.byTooltip('Reply'), kind: .mouse);
      expect(replies, [theirs]);
      await mouse.moveTo(const Offset(400, 700));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Reply'), findsNothing);
    });

    testWidgets('opens everything with a right click', (tester) async {
      await show(tester, theirs, size: const Size(1180, 820));
      await tester.tap(
        find.byType(MessageText),
        kind: .mouse,
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOne);
    });
  });

  testWidgets('a screen reader gets the same actions', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, theirs);
    final node = tester.getSemantics(find.bySemanticsLabel(RegExp('ada')));
    final actions = [
      for (final id in node.getSemanticsData().customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label,
    ];
    expect(actions, containsAll(['Reply', 'More actions']));
    semantics.dispose();
  });

  for (final (size, scale) in [
    (const Size(320, 640), 2.0),
    (const Size(800, 360), 1.0),
    (const Size(1180, 820), 1.0),
  ]) {
    testWidgets('the sheet fits $size at $scale, with room for a finger', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await show(tester, ours, size: size, textScale: scale);
      await hold(tester);
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Pick an emoji').hitTestable(), findsOne);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  }
}
