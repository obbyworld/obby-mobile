import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:obby_mobile/data/net/media_format.dart';

void main() {
  for (final (name, format, safe) in [
    ('cat.png', MediaFormat.png, 'cat.png'),
    ('cat.png', MediaFormat.jpeg, 'cat.jpg'),
    ('../../etc/cat.png', MediaFormat.png, '_.._etc_cat.png'),
    ('.hidden', MediaFormat.png, 'image.png'),
    ('', MediaFormat.webp, 'image.webp'),
    ('', MediaFormat.mp4, 'video.mp4'),
    ('photo\u202egnp.exe', MediaFormat.gif, 'photognp.gif'),
    (r'a\b:c.png', MediaFormat.png, 'a_b_c.png'),
    ('notes.tar.gz', null, 'notes.tar.gz'),
    ('README', null, 'README'),
    ('a.${'x' * 300}', null, 'a.${'x' * 11}'),
    ('.', null, 'file.'),
    ('猫' * 200, MediaFormat.png, '${'猫' * 60}.png'),
  ]) {
    test(
      '"$name" becomes $safe',
      () => expect(safeFileName(name, format), safe),
    );
  }

  group('what stays behind', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('left_behind'));
    tearDown(() => folder.deleteSync(recursive: true));

    File put(String name) =>
        File('${folder.path}/$name')..createSync(recursive: true);

    test('of sharing and saving is nothing', () async {
      put('share_plus/cat.png');
      put('hand_overXy1/cat.png');
      final other = put('avatar.png');
      await deleteCopies(folder);
      expect(folder.listSync().map((it) => it.path), [other.path]);
    });
  });
}
