import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';
import 'package:obby_mobile/ui/message_text/piece_spans.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/readable_color.dart';

import 'hostile_messages.dart';
import 'pump_message.dart';

void main() {
  final tapped = <String>[];
  setUp(tapped.clear);

  MessageText message(
    String text, {
    PictureBuilder? emoji,
    PictureBuilder? pictures,
    VoidCallback? onShowMore,
  }) => MessageText(
    parser.parse(text),
    onLink: (address, shownText) => tapped.add('$shownText > $address'),
    channelAction: (channel) =>
        channel == '#known' ? () => tapped.add(channel) : null,
    emoji: emoji,
    pictures: pictures,
    onShowMore: onShowMore,
  );

  testWidgets('a tapped link reports its address and what it said', (
    tester,
  ) async {
    await pumpApp(tester, message('go [here](https://example.org) now'));
    await tester.tapOnText(find.textRange.ofSubstring('here'));
    await tester.tapOnText(find.textRange.ofSubstring('now'));
    expect(tapped, ['here > https://example.org']);
  });

  testWidgets('a link of several styles reports all that it said', (
    tester,
  ) async {
    await pumpApp(
      tester,
      message('[bank**.example**](https://evil.example) https://evil.example'),
    );
    await tester.tapOnText(find.textRange.ofSubstring('bank'));
    await tester.tapOnText(find.textRange.ofSubstring('.example').first);
    await tester.tapOnText(find.textRange.ofSubstring('evil.example'));
    expect(tapped, [
      'bank.example > https://evil.example',
      'bank.example > https://evil.example',
      'evil.example > https://evil.example',
    ]);
  });

  testWidgets('a right-to-left message leaves an address in its order', (
    tester,
  ) async {
    await pumpApp(tester, message('שלום https://example.org/שלום/end'));
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText),
    );
    final shown = paragraph.text.toPlainText();
    double leftOf(String part) {
      final start = shown.indexOf(part);
      return paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: start + part.length),
          )
          .first
          .left;
    }

    expect(leftOf('example.org'), lessThan(leftOf('end')));
  });

  testWidgets('only a channel with an action can be tapped', (tester) async {
    await pumpApp(tester, message('#known #other'));
    await tester.tapOnText(find.textRange.ofSubstring('#known'));
    await tester.tapOnText(find.textRange.ofSubstring('#other'));
    expect(tapped, ['#known']);
  });

  testWidgets('a tap survives a rebuild between down and up', (tester) async {
    await pumpApp(tester, message('https://example.org'));
    final touch = await tester.startGesture(
      tester.getTopLeft(find.byType(MessageText)) + const Offset(20, 10),
    );
    await pumpApp(tester, message('https://example.org'));
    await touch.up();
    expect(tapped, ['example.org > https://example.org']);
  });

  testWidgets('a picture without a drawing stays text', (tester) async {
    const text = ':wave: ![cat](https://example.org/c.png)';
    await pumpApp(
      tester,
      message(text, emoji: (_, _) => null, pictures: (_, _) => null),
    );
    await tester.tapOnText(find.textRange.ofSubstring('cat'));
    expect(tapped, ['cat > https://example.org/c.png']);
    expect(find.textContaining(':wave:'), findsOneWidget);

    final drawn = <String>[];
    Widget draw(BuildContext context, String value) {
      drawn.add(value);
      return const SizedBox.square(dimension: 20);
    }

    await pumpApp(tester, message(text, emoji: draw, pictures: draw));
    expect(drawn, ['wave', 'https://example.org/c.png']);
    expect(find.bySemanticsLabel(':wave:'), findsOneWidget);
    expect(find.bySemanticsLabel('cat'), findsOneWidget);
  });

  testWidgets('no message brings its own picture or page', (tester) async {
    await pumpApp(
      tester,
      message('<img src="https://e.example/a.png"> ![x](https://e.example/b)'),
    );
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('code is copied as it was sent', (tester) async {
    Object? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'];
        }
        return null;
      },
    );
    await pumpApp(tester, message('```dart\nfinal **a** = 1;\n```'));
    expect(tester.getSize(find.byType(CopyButton)).height, 48);
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();
    expect(copied, 'final **a** = 1;');
    expect(find.byTooltip('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byTooltip('Copy'), findsOneWidget);
  });

  testWidgets('wide code and tables scroll inside their own box', (
    tester,
  ) async {
    await pumpApp(
      tester,
      message(
        '```\n${'wide ' * 40}\n```\n'
        '|${'column|' * 9}\n|${'-|' * 9}\n|${'cell|' * 9}',
      ),
    );
    final sideways = find.byWidgetPredicate(
      (widget) =>
          widget is SingleChildScrollView &&
          widget.scrollDirection == Axis.horizontal,
    );
    expect(sideways, findsNWidgets(2));
    for (final box in sideways.evaluate().toList()) {
      final finder = find.byWidget(box.widget);
      expect(tester.getSize(finder).width, lessThanOrEqualTo(390));
      await tester.drag(finder, const Offset(-100, 0));
      await tester.pump();
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: finder, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.pixels, greaterThan(0));
    }
  });

  testWidgets('a cut message offers the rest', (tester) async {
    var isAsked = false;
    await pumpApp(
      tester,
      message('a ' * 9000, onShowMore: () => isAsked = true),
    );
    await tester.scrollUntilVisible(find.text('Show more'), 500);
    await tester.tap(find.text('Show more'));
    expect(isAsked, isTrue);
  });

  testWidgets('each line reads in the direction of its first letter', (
    tester,
  ) async {
    await pumpApp(tester, message('# title\nשלום title\nplain שלום\n- 1 שלום'));
    expect(
      [
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          if (text.textSpan != null) text.textDirection,
      ],
      [
        TextDirection.ltr,
        TextDirection.rtl,
        TextDirection.ltr,
        TextDirection.rtl,
      ],
    );
  });

  group('nothing overflows at 320 wide with large text:', () {
    hostileMessages.forEach((name, text) {
      testWidgets(name, (tester) async {
        await pumpApp(
          tester,
          message(text),
          size: const Size(320, 640),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
      });
    });
  });

  for (final brightness in Brightness.values) {
    test('every sent colour is readable on ${brightness.name}', () {
      final colors = brightness == Brightness.dark
          ? ObbyColors.dark
          : ObbyColors.light;
      for (var red = 0; red < 256; red += 51) {
        for (var green = 0; green < 256; green += 51) {
          for (var blue = 0; blue < 256; blue += 51) {
            final ink = Color.fromARGB(255, red, green, blue);
            for (final surface in [
              colors.chat,
              ink,
              Color.fromARGB(255, blue, red, green),
            ]) {
              expect(
                contrastOf(readableOn(ink, surface), surface),
                greaterThanOrEqualTo(4.5),
              );
            }
          }
        }
      }
      expect(readableOn(colors.text, colors.chat), colors.text);
    });
  }

  group('the link question', () {
    const plain = (
      host: 'example.org',
      address: 'https://example.org/a',
      shownAs: null,
      hasLogin: false,
      isLookalike: false,
      isPlaintext: false,
    );

    Future<List<bool>> open(WidgetTester tester, LinkFacts facts) async {
      final answers = <bool>[];
      await pumpApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answers.add(await askToOpenLink(context, facts)),
            child: const Text('tap'),
          ),
        ),
      );
      await tester.tap(find.text('tap'));
      await tester.pumpAndSettle();
      return answers;
    }

    testWidgets('is answered with yes only by its button', (tester) async {
      for (final (answer, expected) in [
        (() => tester.tap(find.text('Open Link')), true),
        (() => tester.tap(find.text('Cancel')), false),
        (() => tester.tapAt(const Offset(5, 5)), false),
      ]) {
        final answers = await open(tester, plain);
        expect(answers, isEmpty);
        await answer();
        await tester.pumpAndSettle();
        expect(answers, [expected]);
      }
    });

    testWidgets('shows a very long host and address in full', (tester) async {
      final host = '${'bank.example.' * 18}evil.example';
      await open(tester, (
        host: host,
        address: 'https://$host/${'a' * 3000}',
        shownAs: 'bank.example',
        hasLogin: true,
        isLookalike: true,
        isPlaintext: true,
      ));
      final shown = tester.renderObject<RenderBox>(find.text(host));
      expect(shown.size.height, greaterThan(100));
      expect(tester.widget<Text>(find.text(host)).maxLines, isNull);
      expect(find.text('Shown as bank.example'), findsOneWidget);
      expect(find.text('Open Link').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
