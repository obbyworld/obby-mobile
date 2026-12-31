@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/viewer/zoomable_picture.dart';

import '../../../tool/demo/messages.dart';
import 'media_rig.dart';

const _sizes = {
  'wide': Size(1600, 900),
  'tall': Size(600, 1000),
  'small': Size(96, 96),
};

void main() {
  setUpAll(loadFonts);

  for (final (look, size, brightness, scale, language, shown) in [
    ('phone', const Size(360, 800), Brightness.dark, 1.0, 'en', 'tall'),
    ('landscape', const Size(800, 360), Brightness.dark, 1.0, 'en', 'wide'),
    ('tablet', const Size(1180, 820), Brightness.light, 1.0, 'en', 'wide'),
    ('large_text', const Size(320, 640), Brightness.light, 2.0, 'de', 'small'),
    ('right_to_left', const Size(360, 800), Brightness.dark, 1.0, 'ja', 'gone'),
  ]) {
    testMedia(look, (tester, rig) async {
      await rig.paint(tester, '/wide.png', _sizes['wide']!);
      await rig.paint(tester, '/tall.png', _sizes['tall']!, hue: 30);
      await rig.paint(tester, '/small.png', _sizes['small']!, hue: 120);
      await rig.show(
        tester,
        [
          for (final name in _sizes.keys)
            demoMessage('magnolia_grandiflora', '$files/$name.png'),
        ],
        size: size,
        brightness: brightness,
        textScale: scale,
        language: language,
        direction: look == 'right_to_left'
            ? TextDirection.rtl
            : TextDirection.ltr,
      );
      final name = shown == 'gone' ? 'small' : shown;
      final picture = find.byWidgetPredicate(
        (it) => it is ChatPicture && it.text.contains('$name.png'),
      );
      await tester.scrollUntilVisible(picture, 100);
      await rig.until(
        tester,
        () => find
            .descendant(of: picture, matching: find.byType(RawImage))
            .evaluate()
            .isNotEmpty,
      );
      if (shown == 'gone') rig.loseFiles();
      await tester.tap(picture);
      await tester.pumpAndSettle();
      await rig.until(
        tester,
        () => shown == 'gone'
            ? find.textContaining('期限').evaluate().isNotEmpty
            : tester
                  .widgetList<RawImage>(
                    find.descendant(
                      of: find.byType(ZoomablePicture),
                      matching: find.byType(RawImage),
                    ),
                  )
                  .any((it) => it.image?.width == _sizes[name]!.width),
      );
      if (shown != 'gone') {
        await rig.until(
          tester,
          () =>
              tester
                  .widget<IconButton>(
                    find.ancestor(
                      of: find.byIcon(Icons.download_rounded),
                      matching: find.byType(IconButton),
                    ),
                  )
                  .onPressed !=
              null,
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/viewer_$look.png'),
      );
    });
  }
}
