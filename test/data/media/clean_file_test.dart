import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/media/cleaning/clean_file.dart';
import 'package:obby_mobile/data/media/cleaning/clean_mp4.dart';
import 'package:obby_mobile/data/media/cleaning/clean_picture.dart';
import 'package:obby_mobile/data/media/cleaning/clean_webm.dart';
import 'package:obby_mobile/data/net/media_format.dart';

import '../net/sample_files.dart';

/// Files of real encoders. Each one has a place and a few words that start with
/// "Secret" in every corner that its format has for that.
Uint8List _sample(String name) =>
    File('test/data/media/samples/$name').readAsBytesSync();

final _secrets = RegExp(
  'Secret|GPS|Exif|xmp|52[.]5|2026|Lavf|location',
  caseSensitive: false,
);

String? _secretIn(Uint8List bytes) =>
    _secrets.firstMatch(latin1.decode(bytes))?.group(0);

Future<List<Uint8List>> _drawn(Uint8List picture) async {
  final codec = await instantiateImageCodec(picture);
  return [
    for (var i = 0; i < codec.frameCount; i++)
      (await (await codec.getNextFrame()).image.toByteData())!.buffer
          .asUint8List(),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('clean'));
  tearDown(() => folder.deleteSync(recursive: true));

  File put(Uint8List bytes, [String name = 'file']) =>
      File('${folder.path}/$name')..writeAsBytesSync(bytes);

  void mockRedraw(Uint8List? drawn) {
    const channel = MethodChannel('world.obby.mobile/pictures');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(channel, (call) async {
            if (drawn == null) return false;
            File(call.arguments as String).writeAsBytesSync(drawn);
            return true;
          });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  for (final name in ['photo.jpg', 'photo.png', 'photo.webp', 'photo.gif']) {
    test('$name keeps its image and nothing else', () async {
      final before = _sample(name);
      expect(_secretIn(before), isNotNull);
      final file = put(before);
      expect(await cleanFile(file), MediaFormat.detect(before));
      final after = file.readAsBytesSync();
      expect(_secretIn(after), isNull);
      expect(await _drawn(after), await _drawn(before));
      await cleanFile(file);
      expect(file.readAsBytesSync(), after, reason: 'it is clean already');
    });
  }

  for (final name in ['film.mp4', 'film.mov', 'film.webm', 'voice.m4a']) {
    test('$name keeps its size, and nothing tells about it', () async {
      final before = _sample(name);
      expect(_secretIn(before), isNotNull);
      final file = put(before);
      await cleanFile(file);
      final after = file.readAsBytesSync();
      expect(_secretIn(after), isNull);
      expect(after, hasLength(before.length));
    });
  }

  test('the film of an iPhone comes out as MP4', () async {
    final file = put(_sample('film.mov'));
    expect(await cleanFile(file), MediaFormat.mp4);
    final film = latin1.decode(file.readAsBytesSync());
    expect(film.substring(4, 12), 'ftypmp42');
    expect(film.substring(16, 20), 'mp42');
    final start = film.indexOf('mp4a');
    final sound = film.substring(start, film.indexOf('stts', start));
    expect(sound.codeUnitAt(13), 0, reason: 'the version');
    expect(sound.substring(32, 40), '\x00\x00\x00\x10free');
    expect(sound, contains('esds'));
    expect(sound, isNot(contains('wave')));
  });

  test('a film stays a MOV when MP4 cannot hold its sound', () async {
    final before = _sample('film.mov');
    final sound = latin1.decode(before).indexOf('mp4a');
    final file = put(before..setAll(sound, 'sowt'.codeUnits));
    expect(await cleanFile(file), MediaFormat.mov);
    final film = latin1.decode(file.readAsBytesSync());
    expect(film.substring(4, 12), 'ftypqt  ');
    expect(film.contains('wave'), isTrue);
  });

  test('a photo that lies on its side comes out upright', () async {
    mockRedraw(_sample('photo.jpg'));
    final file = put(_sample('turned.jpg'));
    expect(await cleanFile(file), MediaFormat.jpeg);
    expect(_secretIn(file.readAsBytesSync()), isNull);
  });

  test('a HEIC photo comes out as a clean JPEG', () async {
    mockRedraw(_sample('photo.jpg'));
    final file = put(_sample('photo.heic'));
    expect(await cleanFile(file), MediaFormat.jpeg);
    expect(_secretIn(file.readAsBytesSync()), isNull);
  });

  for (final (what, name, bytes) in <(String, String, Uint8List)>[
    ('a photo that the system cannot open', 'a.heic', _sample('photo.heic')),
    ('half a PNG', 'a.png', _sample('photo.png').sublist(0, 200)),
    ('half a film', 'a.mp4', _sample('film.mp4').sublist(0, 5000)),
    ('an original of a camera', 'a.bin', bytesOf(['II*', 0, 8, 0, 0, 0])),
    ('a film of a kind we do not know', 'a.avi', bytesOf(['RIFF    AVI '])),
    ('a drawing', 'a.svg', bytesOf(['<svg/>'])),
  ]) {
    test('$what is refused', () async {
      mockRedraw(null);
      await expectLater(
        cleanFile(put(bytes, name)),
        throwsA(isA<UncleanFile>()),
      );
    });
  }

  test('a document stays as it is', () async {
    final text = bytesOf(['Secret notes']);
    final file = put(text, 'notes.txt');
    expect(await cleanFile(file), isNull);
    expect(file.readAsBytesSync(), text);
  });

  /// Every byte of a file once with each of a few other values. Nothing may
  /// throw, take long, or grow the file.
  Iterable<Uint8List> damaged(Uint8List whole) sync* {
    for (var at = 0; at < whole.length; at++) {
      for (final value in [0, 1, 0x7f, 0xff]) {
        yield Uint8List.fromList(whole)..[at] = value;
      }
    }
  }

  for (final name in ['turned.jpg', 'photo.png', 'photo.webp', 'photo.gif']) {
    test('no changed byte breaks the reader of $name', () {
      final whole = _sample(name);
      final format = MediaFormat.detect(whole)!;
      for (final file in damaged(whole)) {
        final clean = cleanPicture(file, format);
        if (clean == null) continue;
        expect(clean.bytes.length, lessThanOrEqualTo(whole.length + 8));
      }
    });
  }

  for (final (name, clean) in [
    ('film.mp4', cleanMp4),
    ('film.mov', cleanMp4),
    ('film.webm', cleanWebm),
  ]) {
    test('no changed byte breaks the reader of $name', () {
      final whole = _sample(name);
      final film = put(whole).openSync(mode: FileMode.append);
      addTearDown(film.closeSync);
      for (final file in damaged(whole)) {
        film
          ..setPositionSync(0)
          ..writeFromSync(file);
        clean(film);
        expect(film.lengthSync(), whole.length);
        film.truncateSync(whole.length);
      }
    });
  }
}
