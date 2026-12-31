@Tags(['golden'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

import '../../../tool/demo/messages.dart';
import 'media_rig.dart';

final List<ChatMessage> _messages = [
  demoMessage('iris', '$files/wide.png', msgid: 'wide'),
  demoMessage('theo', 'The other side :wave: $files/tall.png', replyTo: 'wide'),
  demoMessage('iris', '$files/small.png'),
  demoMessage(
    'ada',
    [for (var i = 0; i < 3; i++) '$files/$i.png', '$files/gone.png'].join(' '),
  ),
  demoMessage('theo', '$files/gone.png'),
  demoMessage('iris', [for (var i = 0; i < 7; i++) '$files/$i.png'].join(' ')),
  demoMessage('mallory', '$stranger/cat.png'),
  demoMessage(
    'ada',
    '$files/article',
    linkPreview: const LinkPreview(
      title: 'A walk along the river',
      snippet: 'Three hours, one bridge and no rain.',
      image: '$files/1.png',
    ),
  ),
];

void main() {
  setUpAll(loadFonts);

  for (final (look, size, brightness, scale, language) in [
    ('phone_dark', const Size(360, 1760), Brightness.dark, 1.0, 'en'),
    ('phone_light', const Size(360, 1760), Brightness.light, 1.0, 'en'),
    ('phone_large_text', const Size(320, 2280), Brightness.dark, 2.0, 'de'),
    ('landscape', const Size(800, 360), Brightness.dark, 1.0, 'en'),
    ('tablet_light', const Size(1180, 820), Brightness.light, 1.0, 'en'),
    ('phone_right_to_left', const Size(360, 1760), Brightness.light, 1.0, 'ja'),
  ]) {
    testMedia(look, (tester, rig) async {
      await _serveAll(tester, rig);
      await rig.show(
        tester,
        _messages,
        size: size,
        brightness: brightness,
        textScale: scale,
        language: language,
        direction: look.endsWith('right_to_left')
            ? TextDirection.rtl
            : TextDirection.ltr,
      );
      await _allArrived(tester, rig);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$look.png'),
      );
    });
  }

  for (final (look, size, brightness, scale, language) in [
    ('dark', const Size(360, 1040), Brightness.dark, 1.0, 'en'),
    ('light', const Size(360, 1040), Brightness.light, 1.0, 'en'),
    ('large_text', const Size(320, 1700), Brightness.dark, 2.0, 'de'),
    ('landscape', const Size(800, 1040), Brightness.dark, 1.0, 'en'),
    ('right_to_left', const Size(360, 1040), Brightness.light, 1.0, 'ja'),
  ]) {
    testMedia('encrypted_$look', (tester, rig) async {
      final picture = (await tester.runAsync(
        () => paintedPicture(const Size(400, 300)),
      ))!;
      final text = 'hello'.codeUnits;
      await rig.show(
        tester,
        [
          rig.encrypted(
            'river.png',
            picture,
            mime: 'image/png',
            caption: 'From the bridge',
          ),
          rig.encrypted(
            'changed.png',
            picture,
            mime: 'image/png',
            isAltered: true,
          ),
          rig.encrypted('voice-message-1.mp3', text, mime: 'audio/mpeg'),
          rig.encrypted(
            'Minutes of the meeting in March, second draft.pdf',
            text,
            mime: 'application/pdf',
            isAltered: true,
          ),
          rig.encrypted('map.svg', text, mime: 'image/svg+xml'),
          rig.encrypted(
            'elsewhere.png',
            picture,
            mime: 'image/png',
            host: stranger,
          ),
          rig.encrypted(
            'nowhere.zip',
            text,
            mime: 'application/zip',
            host: 'https://192.168.1.1',
          ),
        ],
        size: size,
        brightness: brightness,
        textScale: scale,
        language: language,
        direction: look == 'right_to_left'
            ? TextDirection.rtl
            : TextDirection.ltr,
      );
      await rig.pictures(tester, 1);
      await tester.tap(find.byIcon(Icons.share_rounded).first);
      final changed = find.text(
        L10n.of(tester.element(find.byType(ListView))).mediaAltered,
      );
      await rig.until(tester, () => changed.evaluate().length == 2);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/encrypted_$look.png'),
      );
    });
  }

  testMedia('phone_loading', (tester, rig) async {
    final hold = Completer<void>();
    final bytes = (await tester.runAsync(
      () => paintedPicture(const Size(800, 600)),
    ))!;
    rig.answers['/a.png'] = (request) async {
      request.response.contentLength = bytes.length;
      request.response.add(bytes.sublist(0, bytes.length * 2 ~/ 3));
      await request.response.flush();
      await hold.future;
      request.response.add(bytes.sublist(bytes.length * 2 ~/ 3));
    };
    await rig.show(tester, [
      demoMessage('iris', '$files/a.png'),
      demoMessage('theo', '$files/a.png $files/a.png?2'),
    ], size: const Size(360, 500));
    await rig.until(
      tester,
      () => tester
          .widgetList<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .any((it) => (it.value ?? 0) > 0.5),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/phone_loading.png'),
    );
    hold.complete();
    await rig.pictures(tester, 3);
  });
}

Future<void> _serveAll(WidgetTester tester, MediaRig rig) async {
  await rig.paint(tester, '/wide.png', const Size(1600, 900));
  await rig.paint(tester, '/tall.png', const Size(600, 1000), hue: 30);
  await rig.paint(tester, '/small.png', const Size(48, 48), hue: 120);
  await rig.paint(tester, '/wave.png', const Size(64, 64), hue: 50);
  for (var i = 0; i < 7; i++) {
    await rig.paint(tester, '/$i.png', const Size(400, 300), hue: i * 50);
  }
  rig.serve('/pack.json', '{"emoji":{"wave":{"url":"wave.png"}}}'.codeUnits);
  rig.media.usePacks(network: '$files/pack.json', chats: const {});
}

/// Waits until nothing on the screen loads any more.
Future<void> _allArrived(WidgetTester tester, MediaRig rig) async {
  bool isDone() =>
      find.textContaining(':wave:').evaluate().isEmpty &&
      tester
          .widgetList<Image>(find.byType(Image))
          .every((it) => _settled(tester, it));
  await rig.until(tester, isDone);
  await tester.pump(const Duration(seconds: 1));
}

bool _settled(WidgetTester tester, Image image) {
  final within = find.descendant(
    of: find.byWidget(image),
    matching: find.byType(RawImage),
  );
  final failed = find.descendant(
    of: find.byWidget(image),
    matching: find.byIcon(Icons.broken_image_outlined),
  );
  return failed.evaluate().isNotEmpty ||
      tester.widgetList<RawImage>(within).any((it) => it.image != null);
}
