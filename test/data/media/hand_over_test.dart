import 'dart:io';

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

  group('what stays behind', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('left_behind'));
    tearDown(() => folder.deleteSync(recursive: true));

    File put(String name, {int hour = 0}) => File('${folder.path}/$name')
      ..createSync(recursive: true)
      ..setLastModifiedSync(DateTime(2026, 1, 1, hour));

    test('of the clipboard is the newest picture', () async {
      const id = '-0d12-4f7a-9c3e-5b6a7c8d9e0f.png';
      final newest = put('0000000b$id', hour: 3);
      put('0000000a$id', hour: 2);
      put('0000000c$id', hour: 1);
      final other = put('avatar.png');
      await deleteOldClips(folder);
      expect(folder.listSync().map((it) => it.path), {newest.path, other.path});
      await deleteOldClips(folder);
      expect(newest.existsSync(), isTrue);
    });

    test('of sharing and saving is nothing', () async {
      put('share_plus/cat.png');
      put('hand_overXy1/cat.png');
      final other = put('avatar.png');
      await deleteCopies(folder);
      expect(folder.listSync().map((it) => it.path), [other.path]);
    });
  });
}
