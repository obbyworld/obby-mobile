import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/preview_card.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/messages.dart';

Future<void> _show(
  WidgetTester tester,
  List<ChatMessage> messages, {
  ChatScope? scope,
  Size size = const Size(360, 800),
  double textScale = 1,
  Locale locale = const Locale('en'),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final shown = scope ?? demoScope(people: demoPeople);
  await tester.pumpWidget(
    MaterialApp(
      theme: obbyTheme(Brightness.dark),
      locale: locale,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Scaffold(
        body: ListView(
          children: [
            for (final line in linesOf(
              demoSaved(messages),
              fold: shown.fold,
              hides: (_) => false,
            ))
              ChatRow(line, scope: shown),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a person goes by the name they chose, beside their nick', (
    tester,
  ) async {
    await _show(tester, [demoMessage('iris', 'hi', account: 'iris')]);
    expect(find.text('Iris'), findsOne);
    expect(find.text('iris'), findsOne);
    expect(find.bySemanticsLabel(RegExp('Verified account')), findsOne);
  });

  testWidgets('a bot tells who asked it, and we do not vouch for it', (
    tester,
  ) async {
    await _show(tester, [
      demoMessage(
        'weather',
        'Sunny',
        invokedBy: const BotInvocation(
          nick: 'iris',
          command: 'forecast',
          options: {'city': 'Lisbon'},
        ),
      ),
    ]);
    expect(
      find.textContaining(
        'The bot says \u2068iris\u2069 ran \u2068/forecast Lisbon\u2069',
      ),
      findsOne,
    );
  });

  testWidgets('a nick is shown once when there is no other name', (
    tester,
  ) async {
    await _show(tester, [demoMessage('theo', 'hi')]);
    expect(find.text('theo'), findsOne);
    expect(find.bySemanticsLabel(RegExp('Verified account')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('IRC operator')), findsOne);
  });

  testWidgets('an old message does not get the name of who has the nick now', (
    tester,
  ) async {
    await _show(tester, [demoMessage('iris', 'hi', account: 'someone')]);
    expect(find.text('Iris'), findsNothing);
    expect(find.text('iris'), findsOne);
  });

  testWidgets('a name appears when the server tells it', (tester) async {
    final person = ValueNotifier<Person?>(null);
    addTearDown(person.dispose);
    final base = demoScope();
    await _show(
      tester,
      [demoMessage('ada', 'hi')],
      scope: ChatScope(
        target: base.target,
        me: base.me,
        can: base.can,
        send: base.send,
        sendAgain: base.sendAgain,
        forgetSend: base.forgetSend,
        onReply: base.onReply,
        recentEmoji: base.recentEmoji,
        emojiTone: base.emojiTone,
        fold: base.fold,
        personOf: (_) => person,
        targetOf: base.targetOf,
        keys: base.keys,
        parser: base.parser,
        ignores: (_) => false,
        hostsOf: (_) => ValueNotifier(null),
        avatars: base.avatars,
        onReplyTo: base.onReplyTo,
        onPerson: base.onPerson,
        onIrcLink: base.onIrcLink,
        messages: base.messages,
      ),
    );
    expect(find.text('Ada'), findsNothing);
    person.value = demoPerson('ada', metadata: {'display-name': 'Ada'});
    await tester.pump();
    expect(find.text('Ada'), findsOne);
  });

  testWidgets('a quote shows who said what, and goes there', (tester) async {
    final went = <String>[];
    await _show(tester, [
      demoMessage('ada', '**tea** at\nfive', msgid: 'a'),
      demoMessage('iris', 'yes', replyTo: 'a'),
      demoMessage('theo', 'late', replyTo: 'gone'),
    ], scope: demoScope(onReplyTo: went.add));
    expect(
      find.descendant(
        of: find.byType(ReplyQuote),
        matching: find.text('tea at five'),
      ),
      findsOne,
    );
    await tester.tap(find.byType(ReplyQuote).first);
    await tester.tap(find.text('Go to reply'));
    expect(went, ['a', 'gone']);
  });

  testWidgets('a reply to a picture says so instead of its address', (
    tester,
  ) async {
    const address = 'https://example.org/sky.jpg';
    await _show(
      tester,
      [
        demoMessage('ada', address, msgid: 'a'),
        demoMessage('iris', 'wow', replyTo: 'a'),
        demoMessage('ada', 'last night $address', msgid: 'b'),
        demoMessage('iris', 'where?', replyTo: 'b'),
      ],
      scope: demoScope(
        people: demoPeople,
        thumbnail: (_, _) => const SizedBox.shrink(),
      ),
    );
    Finder quoted(String text) =>
        find.descendant(of: find.byType(ReplyQuote), matching: find.text(text));
    expect(quoted('Image'), findsOne);
    expect(quoted('last night'), findsOne);
  });

  testWidgets('an action starts with the name, before code as well', (
    tester,
  ) async {
    const action = MessageKindCtcp(command: 'ACTION');
    await _show(tester, [
      demoMessage('ada', 'waves', kind: action),
      demoMessage('theo', '```\ncode\n```', kind: action),
    ]);
    expect(
      find.textContaining('ada\u2069 waves  9:30', findRichText: true),
      findsOne,
    );
    expect(find.textContaining('theo', findRichText: true), findsOne);
  });

  testWidgets('a deleted message shows nothing of what it said', (
    tester,
  ) async {
    await _show(tester, [
      demoMessage(
        'ada',
        'my password',
        msgid: 'a',
        linkPreview: const LinkPreview(title: 'secret page'),
        redacted: const Redaction(by: 'ada'),
      ),
      demoMessage('iris', 'what?', replyTo: 'a'),
      demoMessage(
        'theo',
        'spam',
        redacted: const Redaction(by: 'iris', reason: 'spam rules'),
      ),
    ]);
    expect(find.textContaining('password'), findsNothing);
    expect(find.textContaining('secret'), findsNothing);
    expect(find.textContaining('Message deleted'), findsExactly(3));
    expect(find.textContaining('spam rules'), findsOne);
  });

  testWidgets('what we cannot decrypt shows no text', (tester) async {
    await _show(tester, [
      demoMessage(
        'ada',
        '?OTRv4 ciphertext',
        encryption: const MessageEncryptionUnreadable(),
      ),
      demoMessage(
        'iris',
        'in the open',
        encryption: const MessageEncryptionUnprotected(),
      ),
    ]);
    expect(find.textContaining('ciphertext'), findsNothing);
    expect(find.textContaining('Encrypted message'), findsOne);
    expect(find.textContaining('Not encrypted'), findsOne);
  });

  testWidgets('a mention is marked, unless the reader turned that off', (
    tester,
  ) async {
    bool isMarked() => tester
        .widgetList<Container>(find.byType(Container))
        .any(
          (container) => switch (container.decoration) {
            BoxDecoration(:final BorderDirectional border) =>
              border.start.color == ObbyColors.dark.mention,
            _ => false,
          },
        );
    final message = demoMessage('ada', 'maya: hi', mentionsMe: true);
    await _show(tester, [message]);
    expect(isMarked(), isTrue);
    await _show(tester, [message], scope: demoScope(marksMentions: false));
    expect(isMarked(), isFalse);
  });

  testWidgets('a preview asks before it opens, and warns of another host', (
    tester,
  ) async {
    await _show(tester, [
      demoMessage(
        'ada',
        'see https://evil.example.org/x',
        linkPreview: const LinkPreview(title: 'bank.example.com'),
      ),
    ]);
    await tester.tap(find.byType(PreviewCard));
    await tester.pumpAndSettle();
    expect(find.byType(OpenLinkDialog), findsOne);
    expect(find.textContaining('evil.example.org'), findsWidgets);
    expect(
      tester.widget<OpenLinkDialog>(find.byType(OpenLinkDialog)).link.shownAs,
      'bank.example.com',
    );
  });

  testWidgets('a link opens only after the reader agreed', (tester) async {
    final opened = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        opened.add(call.arguments);
        return true;
      },
    );
    await _show(tester, [demoMessage('ada', 'https://example.org/x')]);
    await tester.tap(find.byType(MessageText));
    await tester.pumpAndSettle();
    expect(find.byType(OpenLinkDialog), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
  });

  testWidgets('a name and an avatar lead to the person by nick', (
    tester,
  ) async {
    final asked = <String>[];
    await _show(tester, [
      demoMessage('iris', 'hi'),
    ], scope: demoScope(people: demoPeople, onPerson: asked.add));
    await tester.tap(find.text('Iris'));
    await tester.tap(find.byType(IdentityCircle));
    expect(asked, ['iris', 'iris']);
  });

  testWidgets('a link to another network stays in the app', (tester) async {
    final asked = <String>[];
    await _show(tester, [
      demoMessage('ada', 'ircs://irc.example.org/ops'),
    ], scope: demoScope(onIrcLink: (link) => asked.add(link.host)));
    await tester.tap(find.byType(MessageText));
    await tester.pumpAndSettle();
    expect(find.byType(OpenLinkDialog), findsNothing);
    expect(asked, ['irc.example.org']);
  });

  testWidgets('a row without a name says it to a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _show(tester, [demoMessage('ada', 'one'), demoMessage('ada', 'two')]);
    expect(find.bySemanticsLabel(RegExp('ada, 9:30.AM[^]*two')), findsOne);
    semantics.dispose();
  });

  for (final (size, scale, locale) in [
    (const Size(320, 700), 2.0, const Locale('de')),
    (const Size(800, 360), 1.0, const Locale('ru')),
    (const Size(1180, 820), 1.0, const Locale('zh')),
  ]) {
    testWidgets('every kind fits $size at $scale', (tester) async {
      final semantics = tester.ensureSemantics();
      final longNick = 'x' * 300;
      final messages = [
        ...demoMessages,
        demoMessage(longNick, 'word' * 400, replyTo: 'a'),
        demoMessage(
          longNick,
          'waves',
          kind: const MessageKindCtcp(command: 'ACTION'),
        ),
        demoMessage(
          longNick,
          'https://example.org/x',
          linkPreview: LinkPreview(title: 'w' * 3000, snippet: 'z' * 9000),
        ),
        demoMessage('ada', 'مرحبا **hello**', replyTo: 'gone'),
      ];
      for (final message in messages) {
        await _show(
          tester,
          [message],
          size: size,
          textScale: scale,
          locale: locale,
        );
        expect(tester.takeException(), isNull, reason: message.text);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      semantics.dispose();
    });
  }
}
