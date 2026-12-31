import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/media/cleaning/clean_file.dart';
import 'package:obby_mobile/data/media/cleaning/clean_mp4.dart';
import 'package:obby_mobile/data/media/cleaning/clean_picture.dart';
import 'package:obby_mobile/data/media/cleaning/clean_webm.dart';
import 'package:obby_mobile/data/media/cleaning/film.dart';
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

  for (final name in [
    'film.mp4',
    'film.mov',
    'film.webm',
    'voice.m4a',
    'pieces.mp4',
  ]) {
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

  test('a sound keeps the times where it starts and ends', () async {
    final before = _sample('voice.m4a');
    final edits = latin1.decode(before).indexOf('elst');
    expect(edits, isPositive);
    final file = put(before);
    await cleanFile(file);
    expect(
      file.readAsBytesSync().sublist(edits, edits + 24),
      before.sublist(edits, edits + 24),
    );
  });

  test('what a camera wrote between the pictures goes', () async {
    final before = _sample('film.mp4');
    final end = latin1.decode(before).indexOf('moov') - 4;
    final mdat = latin1.decode(before).indexOf('mdat') - 4;
    final note = bytesOf(['Secret place 52.5200']);
    final file = put(
      bytesOf([
        before.sublist(0, mdat),
        big32(end - mdat + note.length),
        before.sublist(mdat + 4, end),
        note,
        before.sublist(end),
      ]),
    );
    final plain = put(before, 'plain');
    await cleanFile(file);
    await cleanFile(plain);
    final (after, expected) = (file.readAsBytesSync(), plain.readAsBytesSync());
    expect(after.sublist(end, end + note.length), everyElement(0));
    expect(after.sublist(mdat + 4, end), expected.sublist(mdat + 4, end));
  });

  for (final (name, size) in [
    ('pcm.mov', 2),
    ('pcm_v1.mov', 3),
    ('pcm_v2.mov', 3),
  ]) {
    // Old programs count each sample of a sound as one byte.
    for (final told in [size, 1]) {
      test('the plain sound of $name stays whole, told $told', () async {
        final before = _sample(name);
        final sizes = latin1.decode(before).lastIndexOf('stsz') + 8;
        expect(before.sublist(sizes, sizes + 4), big32(size));
        before.setAll(sizes, big32(told));
        final file = put(before);
        await cleanFile(file);
        final (from, to) = (36, latin1.decode(before).indexOf('moov') - 4);
        expect(
          file.readAsBytesSync().sublist(from, to),
          before.sublist(from, to),
        );
      });
    }
  }

  test('a film that scatters its sound over too many places is refused', () {
    // The table of the places is the last box of the track.
    Uint8List scattered(int count, {required int apart}) {
      final whole = _sample('pcm.mov');
      final text = latin1.decode(whole);
      final sound = text.lastIndexOf('soun');
      Uint8List box(String name, List<Object> parts) {
        final content = bytesOf(parts);
        return bytesOf([big32(content.length + 8), name, content]);
      }

      final stsd = text.indexOf('stsd', sound) - 4;
      final kinds = whole.sublist(
        stsd,
        stsd + ByteData.sublistView(whole).getUint32(stsd),
      );
      final places = Uint8List(count * 4);
      final view = ByteData.sublistView(places);
      for (var i = 0; i < count; i++) {
        view.setUint32(i * 4, i * apart);
      }
      return bytesOf([
        box('ftyp', ['qt  ', big32(0)]),
        box('moov', [
          box('trak', [
            box('mdia', [
              box('hdlr', [big32(0), 'mhlr', 'soun', big32(0)]),
              box('minf', [
                box('stbl', [
                  kinds,
                  box('stsz', [big32(0), big32(2), big32(count)]),
                  box('stsc', [
                    big32(0),
                    big32(1),
                    ...[1, 1, 1].map(big32),
                  ]),
                  box('stco', [big32(0), big32(count), places]),
                ]),
              ]),
            ]),
          ]),
        ]),
      ]);
    }

    bool isClean(Uint8List film) {
      final file = put(film).openSync(mode: FileMode.append);
      addTearDown(file.closeSync);
      return cleanMp4(Film(file));
    }

    expect(isClean(scattered(1 << 21, apart: 2)), isTrue, reason: 'they touch');
    expect(isClean(scattered(1 << 21, apart: 4)), isFalse);
    expect(isClean(scattered(1 << 10, apart: 4)), isTrue);
  });

  test('a film in pieces keeps no box that we do not know', () async {
    final before = _sample('pieces.mp4');
    final header = latin1.decode(before).indexOf('mfhd') - 4;
    final piece = latin1.decode(before).indexOf('moof') - 4;
    final note = bytesOf([big32(28), 'uuidSecret 52.5200 13.40']);
    final length = ByteData.sublistView(before).getUint32(piece);
    final file = put(
      bytesOf([
        before.sublist(0, piece),
        big32(length + note.length),
        before.sublist(piece + 4, header),
        note,
        before.sublist(header),
      ]),
    );
    await cleanFile(file);
    expect(_secretIn(file.readAsBytesSync()), isNull);
  });

  test('a film without a brand is one too', () async {
    final before = _sample('film.mov')..setAll(4, 'wide'.codeUnits);
    final file = put(before);
    expect(await cleanFile(file), MediaFormat.mov);
    expect(_secretIn(file.readAsBytesSync()), isNull);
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
    ('an original of Olympus', 'a', bytesOf(['IIRO', 8, 0, 0, 0])),
    ('an original of Panasonic', 'a', bytesOf(['IIU', 0, 24, 0, 0, 0])),
    ('an original of Fujifilm', 'a', bytesOf(['FUJIFILMCCD-RAW 0201'])),
    ('an original of Sigma', 'a', bytesOf(['FOVb', 0, 0, 3, 0])),
    ('an original of Minolta', 'a', bytesOf([0, 'MRM', 0, 0, 1, 0])),
    ('an original of Canon', 'a', bytesOf([0, 0, 0, 24, 'ftypcrx ', 0])),
    ('a JPEG 2000', 'a', bytesOf([0, 0, 0, 12, 'jP  \r\n\x87\n'])),
    ('a JPEG XL', 'a', bytesOf([0, 0, 0, 12, 'JXL \r\n\x87\n'])),
    ('a film of a kind we do not know', 'a', bytesOf(['RIFF    AVI '])),
    ('a film of a camcorder', 'a.mts', bytesOf([0, 0, 0, 0, 'G@', 0, 16])),
    ('a film with its place in pieces', 'a', _sample('pieces_with_text.mp4')),
    ('a drawing', 'a.svg', bytesOf(['<svg/>'])),
  ]) {
    test('$what is refused', () async {
      mockRedraw(null);
      final file = put(bytes, name);
      await expectLater(cleanFile(file), throwsA(isA<UncleanFile>()));
      expect(file.readAsBytesSync(), bytes);
    });
  }

  for (final (name, content) in [
    ('notes.txt', 'Secret notes'),
    ('MMORPG', 'MMORPG night'),
    ('index.ts', 'export {};'),
  ]) {
    test('$name stays as it is', () async {
      final text = bytesOf([content]);
      final file = put(text, name);
      expect(await cleanFile(file), isNull);
      expect(file.readAsBytesSync(), text);
    });
  }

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
    ('pieces.mp4', cleanMp4),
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
        final isClean = clean(Film(film, isTrial: true));
        expect(clean(Film(film)), isClean);
        expect(film.lengthSync(), whole.length);
      }
    });
  }
}
