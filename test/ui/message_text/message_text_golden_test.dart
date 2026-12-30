@Tags(['golden'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';
import 'package:obby_mobile/ui/message_text/trusted_pictures.dart';

import 'pump_message.dart';

const _prose = '''
# Release notes
**Bold**, *italic*, ~~gone~~, __bold__ and `inline code`, ***both***.
bob: see https://example.org/a/long/path/that/keeps/going/and/going?with=parameters in #obby :wave:
> a quote
>> inside a quote
- first
  - nested with a second line because it is long enough to wrap
1. numbered
### Smaller heading
שלום עולם, https://example.org מה קורה
Donaudampfschifffahrtsgesellschaftskapitänsmützenabzeichenfabrikdirektor''';

const _blocks = '''
```dart
// Says hello to everyone.
void main() => print('hello, a string that is longer than the phone is wide');
const answer = 42;
```
| Name | Amount | Note |
|:--|--:|:-:|
| apples | 12 | **fresh** |
| pears | 3 | a note that is long enough to wrap inside its own column |
```
no language
```''';

final String _colors = [
  '\x0304red \x0308yellow \x0309lime \x0302navy \x0301black \x0300white\x03',
  '\x0300,04 white on red \x0f \x0308,00 yellow on white \x0f',
  '\x0301,01 black on black \x0f \x16 reverse \x16 \x1funderline\x1f',
  '\x1estrike\x1e \x11mono\x11 \x02\x1dboth\x0f',
  for (var i = 0; i < 99; i++) '\x03${'$i'.padLeft(2, '0')}$i',
].join(' ');

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Recursive', 'assets/fonts/Recursive.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  const looks = [
    ('phone_dark', Size(390, 844), Brightness.dark, 1.0),
    ('phone_light', Size(390, 844), Brightness.light, 1.0),
    ('small_large_text', Size(320, 1400), Brightness.light, 2.0),
    ('tablet_dark', Size(1024, 768), Brightness.dark, 1.0),
  ];

  for (final (look, size, brightness, textScale) in looks) {
    for (final (name, text) in [
      ('prose', _prose),
      ('blocks', _blocks),
      ('colors', _colors),
    ]) {
      testWidgets('$name, $look', (tester) async {
        await pumpApp(
          tester,
          MessageText(
            parser.parse(text),
            onLink: (_, _) {},
            channelAction: (_) => () {},
            emoji: TrustedPictures<Color>(
              trust: (code) => code == 'wave' ? Colors.orange : null,
              build: (_, color) =>
                  AspectRatio(aspectRatio: 1, child: ColoredBox(color: color)),
            ),
          ),
          size: size,
          brightness: brightness,
          textScale: textScale,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${name}_$look.png'),
        );
      });
    }

    testWidgets('the link question, $look', (tester) async {
      await pumpApp(
        tester,
        const OpenLinkDialog((
          host: 'xn--pple-43d.a-very-long-name-that-has-to-wrap.example:8443',
          address:
              'http://user@xn--pple-43d.a-very-long-name-that-has-to-wrap'
              '.example:8443/login?next=https://bank.example/%E2%80%AEaccount',
          shownAs: 'bank.example',
          hasLogin: true,
          isLookalike: true,
          isPlaintext: true,
        )),
        size: size,
        brightness: brightness,
        textScale: textScale,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/link_$look.png'),
      );
    });
  }
}
