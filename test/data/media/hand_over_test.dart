import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/media_format.dart';

void main() {
  for (final (name, format, safe) in [
    ('cat.png', MediaFormat.png, 'cat.png'),
    ('cat.png', MediaFormat.jpeg, 'cat.jpg'),
    ('../../etc/cat.png', MediaFormat.png, '_.._etc_cat.png'),
    ('.hidden', MediaFormat.png, 'image.png'),
    ('', MediaFormat.webp, 'image.webp'),
    ('photo\u202egnp.exe', MediaFormat.gif, 'photognp.gif'),
    (r'a\b:c.png', MediaFormat.png, 'a_b_c.png'),
    ('猫' * 200, MediaFormat.png, '${'猫' * 60}.png'),
  ]) {
    test(
      '"$name" becomes $safe',
      () => expect(safeFileName(name, format), safe),
    );
  }
}
