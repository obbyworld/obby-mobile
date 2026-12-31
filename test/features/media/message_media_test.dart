import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/preview_card.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';

import '../../../tool/demo/messages.dart';
import 'media_rig.dart';

void main() {
  testMedia('a message that is only a picture shows only the picture', (
    tester,
    rig,
  ) async {
    await rig.paint(tester, '/a.png', const Size(400, 300));
    await rig.show(tester, [demoMessage('iris', '$files/a.png')]);
    expect(find.byType(MessageText), findsNothing);
    await rig.pictures(tester, 1);
  });

  testMedia('a quote shows the picture of its message', (tester, rig) async {
    await rig.paint(tester, '/a.png', const Size(400, 300));
    await rig.show(tester, [
      demoMessage('iris', '$files/a.png', msgid: 'a'),
      demoMessage('theo', 'nice', replyTo: 'a'),
      demoMessage('iris', 'just text', msgid: 'b'),
      demoMessage('theo', 'yes', replyTo: 'b'),
      demoMessage('mallory', 'https://evil.example.test/a.png', msgid: 'c'),
      demoMessage('theo', 'no', replyTo: 'c'),
    ]);
    final quotes = find.byType(ReplyQuote);
    expect(quotes, findsNWidgets(3));
    expect(
      find.descendant(of: quotes.first, matching: find.byType(SmallPicture)),
      findsOne,
    );
    expect(find.byType(SmallPicture), findsOne);
    expect(tester.getSize(quotes.first), tester.getSize(quotes.at(1)));
    await rig.pictures(tester, 2);
  });

  for (final (what, text) in [
    ('a name for the link', '[my cat]($files/a.png)'),
    ('a link we do not show', '$files/a.png $files/notes'),
  ]) {
    testMedia('a picture with $what keeps its text', (tester, rig) async {
      await rig.show(tester, [demoMessage('iris', text)]);
      expect(find.byType(MessageText), findsOne);
      expect(find.byType(ChatPicture), findsOne);
    });
  }

  testMedia('a text leaves out the addresses at its end that are shown', (
    tester,
    rig,
  ) async {
    await rig.paint(tester, '/a.png', const Size(400, 300));
    final link = find.textContaining('files.example', findRichText: true);
    await rig.show(tester, [
      demoMessage('iris', 'Harvest day\n$files/a.png $files/b.mp3'),
    ]);
    expect(find.text('Harvest day', findRichText: true), findsOne);
    expect(link, findsNothing);
    expect(find.byType(ChatPicture), findsOne);
    expect(find.bySemanticsLabel(RegExp('files.example.*a.png')), findsOne);
    expect(find.bySemanticsLabel(RegExp('files.example.*b.mp3')), findsOne);

    await rig.pictures(tester, 1);
    await tester.tap(find.byTooltip('Play'));
    await rig.until(tester, () => link.evaluate().isNotEmpty);
  });

  testMedia('a text keeps its addresses while media is off', (
    tester,
    rig,
  ) async {
    rig.values.of(Setting.mediaLevel).value = MediaLevel.off;
    await rig.show(tester, [demoMessage('iris', 'Harvest day $files/a.png')]);
    expect(find.textContaining('a.png', findRichText: true), findsOne);
  });

  testMedia('an address stays before other words, and beside one that is not '
      'shown', (tester, rig) async {
    await rig.show(tester, [
      demoMessage('iris', '$files/a.png is mine'),
      demoMessage('theo', 'and $files/a.png $files/notes'),
      demoMessage('iris', 'see $files/notes $files/a.png'),
    ]);
    expect(find.textContaining('a.png', findRichText: true), findsNWidgets(2));
    expect(find.textContaining('notes', findRichText: true), findsNWidgets(2));
  });

  testMedia('an action keeps the line that says who did it', (
    tester,
    rig,
  ) async {
    await rig.show(tester, [
      demoMessage(
        'iris',
        '$files/a.png',
        kind: const MessageKindCtcp(command: 'ACTION'),
      ),
    ]);
    expect(find.byType(MessageText), findsOne);
    expect(find.byType(ChatPicture), findsOne);
  });

  testMedia('a picture takes the place of its own preview', (
    tester,
    rig,
  ) async {
    const preview = LinkPreview(title: 'a.png');
    await rig.show(tester, [
      demoMessage('iris', '$files/a.png', linkPreview: preview),
      demoMessage('theo', '$files/page $files/a.png', linkPreview: preview),
    ]);
    expect(find.byType(ChatPicture), findsNWidgets(2));
    expect(find.byType(PreviewCard), findsOne);
  });

  testMedia('nothing moves when a picture arrives', (tester, rig) async {
    final hold = Completer<void>();
    final bytes = await tester.runAsync(
      () => paintedPicture(const Size(300, 900)),
    );
    rig.answers['/a.png'] = (request) async {
      await hold.future;
      request.response.add(bytes!);
    };
    await rig.show(tester, [
      demoMessage('iris', '$files/a.png'),
      demoMessage('theo', 'nice'),
      demoMessage('iris', '$files/a.png $files/missing.png'),
      demoMessage('theo', 'more'),
    ]);
    final before = [
      tester.getTopLeft(find.text('nice')),
      tester.getTopLeft(find.text('more')),
    ];
    hold.complete();
    await rig.pictures(tester, 2);
    await rig.until(
      tester,
      () => find.byIcon(Icons.broken_image_outlined).evaluate().isNotEmpty,
    );
    expect([
      tester.getTopLeft(find.text('nice')),
      tester.getTopLeft(find.text('more')),
    ], before);
  });

  testMedia('we know the size of a picture we have before it is drawn', (
    tester,
    rig,
  ) async {
    await rig.paint(tester, '/a.png', const Size(300, 900));
    final messages = [demoMessage('iris', '$files/a.png')];
    await rig.show(tester, messages);
    await rig.pictures(tester, 1);
    final size = tester.getSize(find.byType(ChatPicture));
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    await rig.show(tester, messages);
    expect(tester.getSize(find.byType(ChatPicture)), size);
    expect(size.height, 180);
    expect(size.width, lessThan(180));
    await rig.pictures(tester, 1);
    expect(rig.requested, ['/a.png']);
  });

  testMedia('four pictures are shown, and how many more there are', (
    tester,
    rig,
  ) async {
    await rig.show(tester, [
      demoMessage(
        'iris',
        [for (var i = 0; i < 6; i++) '$files/$i.png'].join(' '),
      ),
    ]);
    expect(find.byType(ChatPicture), findsNWidgets(4));
    expect(find.text('+2'), findsOne);
  });

  group('a picture of a stranger', () {
    testMedia('stays a link until the reader loads it', (tester, rig) async {
      await rig.paint(tester, '/a.png', const Size(400, 300));
      await rig.show(tester, [demoMessage('mallory', '$stranger/a.png')]);
      expect(find.byType(ChatPicture), findsNothing);
      await tester.tapOnText(find.textRange.ofSubstring('.example'));
      await tester.pumpAndSettle();
      expect(rig.canary.heardNothing, isTrue);
      await tester.tap(find.text('Show in chat'));
      await tester.pumpAndSettle();
      expect(find.byType(MessageText), findsNothing);
      await rig.pictures(tester, 1);
    });

    testMedia('loads by itself when the reader wants all', (tester, rig) async {
      await rig.show(tester, [demoMessage('mallory', '$stranger/a.png')]);
      expect(find.byType(ChatPicture), findsNothing);
      rig.values.of(Setting.mediaLevel).value = MediaLevel.external;
      await tester.pump();
      expect(find.byType(ChatPicture), findsOne);
    });
  });

  testMedia('a file host loads nothing while media is off', (
    tester,
    rig,
  ) async {
    rig.values.of(Setting.mediaLevel).value = MediaLevel.off;
    await rig.show(tester, [
      demoMessage(
        'iris',
        '$files/a.png',
        linkPreview: const LinkPreview(title: 'a', image: '$files/b.png'),
      ),
    ]);
    expect(find.byType(Image), findsNothing);
    await tester.tapOnText(find.textRange.ofSubstring('.example'));
    await tester.pumpAndSettle();
    expect(find.text('Show in chat'), findsOne);
    expect(rig.canary.heardNothing, isTrue);
  });

  for (final (what, status, reason) in [
    ('is gone', HttpStatus.notFound, 'This image has expired'),
    ('does not come', HttpStatus.badGateway, 'Could not load this image'),
  ]) {
    testMedia('a picture that $what says so, and can be asked for again', (
      tester,
      rig,
    ) async {
      rig.answers['/a.png'] = (request) async =>
          request.response.statusCode = status;
      await rig.show(tester, [demoMessage('iris', '$files/a.png')]);
      await rig.until(tester, () => find.text(reason).evaluate().isNotEmpty);
      await rig.paint(tester, '/a.png', const Size(400, 300));
      await tester.tap(find.byType(ChatPicture));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show in chat'));
      await tester.pumpAndSettle();
      await rig.pictures(tester, 1);
      expect(find.text(reason), findsNothing);
    });
  }

  testMedia('a picture that moved can be loaded from where it is', (
    tester,
    rig,
  ) async {
    rig.answers['/a.png'] = (request) async => request.response
      ..statusCode = HttpStatus.found
      ..headers.set('location', '$stranger/b.png');
    await rig.paint(tester, '/b.png', const Size(400, 300));
    await rig.show(tester, [demoMessage('iris', '$files/a.png')]);
    for (final host in ['files.example.test', 'stranger.example.test']) {
      await rig.until(
        tester,
        () => find.text('Could not load this image').evaluate().isNotEmpty,
      );
      expect(rig.canary.lookups.toSet(), {'files.example.test'});
      await tester.tap(find.byType(ChatPicture));
      await tester.pumpAndSettle();
      expect(find.text(host), findsOne);
      await tester.tap(find.text('Show in chat'));
      await tester.pumpAndSettle();
    }
    await rig.pictures(tester, 1);
  });

  testMedia('a tapped picture that fails is asked for once, however often it '
      'is said', (tester, rig) async {
    rig.answers['/a.png'] = (request) async =>
        request.response.statusCode = HttpStatus.notFound;
    ChatMessage message(int minutes) => demoMessage(
      'mallory',
      '$stranger/a.png',
      after: Duration(minutes: minutes),
    );
    Future<void> load() async {
      await tester.tap(find.text('Show in chat'));
      await tester.pumpAndSettle();
      await rig.until(
        tester,
        () => find.text('This image has expired').evaluate().isNotEmpty,
      );
    }

    await rig.show(tester, [message(0)]);
    await tester.tapOnText(find.textRange.ofSubstring('.example'));
    await tester.pumpAndSettle();
    await load();
    for (var more = 1; more < 5; more++) {
      await rig.show(tester, [for (var i = 0; i <= more; i++) message(i)]);
      await rig.until(
        tester,
        () => find.text('This image has expired').evaluate().length == more + 1,
      );
    }
    expect(rig.requested, hasLength(1));

    await tester.tap(find.byType(ChatPicture).first);
    await tester.pumpAndSettle();
    await load();
    expect(rig.requested, hasLength(2));
  });

  testMedia('an encrypted message shows its links only', (tester, rig) async {
    rig.values.of(Setting.mediaLevel).value = MediaLevel.external;
    await rig.show(tester, [
      for (final encryption in [
        const MessageEncryptionEncrypted(),
        const MessageEncryptionUnprotected(),
      ])
        demoMessage(
          'ada',
          '$files/a.png',
          encryption: encryption,
          linkPreview: const LinkPreview(title: 'a', image: '$files/b.png'),
        ),
    ]);
    expect(find.byType(Image), findsNothing);
    expect(find.byType(PreviewCard), findsNothing);
    await tester.tapOnText(find.textRange.ofSubstring('.example').first);
    await tester.pumpAndSettle();
    expect(find.text('Open Link'), findsOne);
    expect(find.text('Show in chat'), findsNothing);
    expect(rig.canary.heardNothing, isTrue);
  });

  testMedia('a picture wider than the room is shown as a whole', (
    tester,
    rig,
  ) async {
    await rig.paint(tester, '/a.png', const Size(1600, 120));
    await rig.show(tester, [demoMessage('iris', '$files/a.png')]);
    await rig.pictures(tester, 1);
    final room = tester.getRect(find.byType(ChatPicture));
    final picture = tester.getRect(find.byType(RawImage));
    expect(picture.width / picture.height, closeTo(1600 / 120, 0.1));
    expect(room.expandToInclude(picture), room);
    expect(picture.width, closeTo(room.width, 0.1));
  });

  testMedia('a screen reader hears what a picture is', (tester, rig) async {
    final semantics = tester.ensureSemantics();
    await rig.show(tester, [demoMessage('iris', '![my cat]($files/a.png)')]);
    expect(
      tester.getSemantics(find.bySemanticsLabel('my cat')),
      isSemantics(
        label: 'my cat',
        isButton: true,
        isImage: true,
        hasTapAction: true,
      ),
    );
    await rig.until(
      tester,
      () => find
          .bySemanticsLabel('This image has expired, my cat')
          .evaluate()
          .isNotEmpty,
    );
    semantics.dispose();
  });

  testMedia('a screen reader hears no name that only the file host made', (
    tester,
    rig,
  ) async {
    const name = '1798728829091898719-8f7d8c2e.png';
    await rig.show(tester, [
      demoMessage('iris', '$files/$name'),
      demoMessage('theo', '![my cat]($files/$name)'),
    ]);
    expect(find.bySemanticsLabel('Image'), findsOne);
    expect(find.bySemanticsLabel(RegExp(name)), findsNothing);
    expect(find.bySemanticsLabel('my cat'), findsOne);
  });

  testMedia('an emoji is drawn once its list and its picture are here', (
    tester,
    rig,
  ) async {
    rig.serve(
      '/pack.json',
      '{"emoji": {"wave": {"url": "wave.png"}, "gone": {"url": "gone.png"}}}'
          .codeUnits,
    );
    await rig.paint(tester, '/wave.png', const Size(64, 64));
    rig.media.usePacks(network: '$files/pack.json', chats: const {});
    await rig.show(tester, [demoMessage('iris', 'hi :wave: :unknown: :gone:')]);
    expect(find.textContaining(':wave:'), findsOne);
    await rig.pictures(tester, 1);
    expect(find.textContaining(':unknown:'), findsOne);
    await rig.until(tester, () => find.text(':gone:').evaluate().isNotEmpty);
    expect(
      tester.getSize(find.byType(SmallPicture).first).height,
      lessThan(40),
    );
  });

  testMedia("a shown message takes the chat's own emoji once they are here", (
    tester,
    rig,
  ) async {
    rig.serve('/n.json', '{"emoji": {"a": {"url": "n.png"}}}'.codeUnits);
    final chatList = Completer<void>();
    rig.answers['/c.json'] = (request) async {
      await chatList.future;
      request.response.write('{"emoji": {"a": {"url": "c.png"}}}');
    };
    await rig.paint(tester, '/n.png', const Size(64, 64));
    await rig.paint(tester, '/c.png', const Size(32, 32));
    rig.media.usePacks(
      network: '$files/n.json',
      chats: const {'#general': '$files/c.json'},
    );
    await rig.show(tester, [demoMessage('iris', 'hi :a:')]);
    int? shownWidth() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .map((it) => it.image?.width)
        .firstOrNull;
    await rig.until(tester, () => shownWidth() == 40);
    chatList.complete();
    await rig.until(tester, () => shownWidth() == 32);
  });

  test('the box of a picture follows its shape within limits', () {
    Size boxOf(Size? natural) => pictureLayout(natural, PictureShape.large).box;
    expect(boxOf(null), const Size(240, 180));
    expect(boxOf(const Size(4000, 2000)), const Size(360, 180));
    expect(boxOf(const Size(100, 5000)), const Size(96, 180));
    expect(boxOf(const Size(16, 16)), const Size(96, 180));
    expect(
      pictureLayout(const Size(16, 16), PictureShape.large).picture,
      const Size(16, 16),
    );
    expect(
      pictureLayout(const Size(4000, 100), PictureShape.tile).box,
      const Size(116, 116),
    );
  });
}
