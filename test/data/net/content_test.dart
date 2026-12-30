import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/content_limits.dart';
import 'package:obby_mobile/data/net/media_format.dart';

import 'sample_files.dart';

void main() {
  group('the first bytes decide the format', () {
    for (final (name, start, format) in [
      ('png', png(1, 1), MediaFormat.png),
      ('jpeg', jpeg(1, 1), MediaFormat.jpeg),
      ('gif', gif(1, 1), MediaFormat.gif),
      ('webp', webp(1, 1), MediaFormat.webp),
      ('avif', avif(1, 1), MediaFormat.avif),
      ('heic', bytesOf([big32(16), 'ftypheic']), MediaFormat.heic),
      ('mp4', bytesOf([big32(16), 'ftypisom']), MediaFormat.mp4),
      ('m4a', bytesOf([big32(16), 'ftypM4A ']), MediaFormat.m4a),
      ('webm', bytesOf([0x1a, 0x45, 0xdf, 0xa3]), MediaFormat.webm),
      ('ogg', bytesOf(['OggS']), MediaFormat.ogg),
      ('flac', bytesOf(['fLaC']), MediaFormat.flac),
      ('wav', bytesOf(['RIFF', big32(0), 'WAVE']), MediaFormat.wav),
      ('tagged mp3', bytesOf(['ID3']), MediaFormat.mp3),
      ('bare mp3', bytesOf([0xff, 0xfb, 0x90]), MediaFormat.mp3),
      ('aac', bytesOf([0xff, 0xf1, 0x50]), MediaFormat.aac),
      ('pdf', bytesOf(['%PDF-1.7']), MediaFormat.pdf),
      ('json', bytesOf([' \n{"a":1}']), MediaFormat.json),
      ('svg', bytesOf(['<svg xmlns="x">']), null),
      ('svg after xml', bytesOf(['<?xml version="1.0"?><svg/>']), null),
      ('html', bytesOf(['<!DOCTYPE html>']), null),
      ('m3u8', bytesOf(['#EXTM3U\n#EXT-X-VERSION:3']), null),
      ('dash', bytesOf(['<MPD xmlns="x">']), null),
      ('plain m3u', bytesOf(['https://evil.example/a.mp3']), null),
      ('avi', bytesOf(['RIFF', big32(0), 'AVI ']), null),
      ('nothing', Uint8List(0), null),
      ('zeros', Uint8List(64), null),
    ]) {
      test(name, () => expect(MediaFormat.detect(start), format));
    }

    // A playlist whose first bytes are "[playlist]" opens like a JSON list,
    // which only an emoji pack may be.
    test('a pls playlist is no media', () {
      expect(
        MediaFormat.detect(bytesOf(['[playlist]\nFile1=x']))?.kind,
        MediaKind.data,
      );
    });
  });

  group('the declared type has to agree', () {
    for (final (format, declared, fits) in [
      (MediaFormat.png, 'image/png', true),
      (MediaFormat.png, 'IMAGE/JPEG; x=y', true),
      (MediaFormat.png, null, true),
      (MediaFormat.png, 'application/octet-stream', true),
      (MediaFormat.png, 'text/html', false),
      (MediaFormat.png, 'image/svg+xml', false),
      (MediaFormat.mp4, 'video/mp4', true),
      (MediaFormat.mp4, 'audio/mp4', true),
      (MediaFormat.mp4, 'application/vnd.apple.mpegurl', false),
      (MediaFormat.mp3, 'audio/mpegurl', false),
      (MediaFormat.mp3, 'audio/x-scpls', false),
      (MediaFormat.ogg, 'application/ogg', true),
      (MediaFormat.pdf, 'application/pdf', true),
      (MediaFormat.pdf, 'image/png', false),
      (MediaFormat.json, 'application/json; charset=utf-8', true),
      (MediaFormat.json, 'text/html', false),
    ]) {
      test('${format.name} as $declared', () {
        expect(format.fits(declared), fits);
      });
    }
  });

  group('an image header is read without decoding', () {
    for (final (format, bytes, header) in [
      (MediaFormat.png, png(300, 200), (300, 200, 1)),
      (MediaFormat.png, png(300, 200, frames: 7), (300, 200, 7)),
      (MediaFormat.jpeg, jpeg(300, 200), (300, 200, 1)),
      (MediaFormat.gif, gif(300, 200, frames: 3), (300, 200, 3)),
      (MediaFormat.gif, gif(3, 2, frameWidth: 60000), (60000, 2, 1)),
      (MediaFormat.webp, webp(300, 200, frames: 4), (300, 200, 4)),
      (MediaFormat.avif, avif(300, 200), (300, 200, 1)),
    ]) {
      test('${format.name} $header', () {
        final (width, height, frames) = header;
        expect(readImageHeader(bytes, format), (
          width: width,
          height: height,
          frames: frames,
        ));
      });
    }
  });

  group('an image is refused', () {
    for (final (reason, format, bytes) in [
      ('over 40 megapixels', MediaFormat.png, png(8000, 5001)),
      ('over 16384 on a side', MediaFormat.png, png(16385, 1)),
      ('with a size beyond 32 bits', MediaFormat.png, png(1 << 31, 1 << 31)),
      ('with no size', MediaFormat.png, png(0, 10)),
      ('over 500 frames', MediaFormat.gif, gif(1, 1, frames: 501)),
      ('over 500 frames', MediaFormat.webp, webp(1, 1, frames: 501)),
      ('over 500 frames', MediaFormat.png, png(1, 1, frames: 501)),
      ('without a readable size', MediaFormat.avif, bytesOf(['ftypavif'])),
      ('that ends in its header', MediaFormat.jpeg, bytesOf([0xff, 0xd8])),
    ]) {
      test('$reason (${format.name})', () {
        expect(isWithinLimits(bytes, format), isFalse);
      });
    }

    test('but not at the limit', () {
      expect(isWithinLimits(png(8000, 5000), MediaFormat.png), isTrue);
      expect(isWithinLimits(gif(1, 1, frames: 500), MediaFormat.gif), isTrue);
    });
  });

  test('json nests 32 levels at most', () {
    Uint8List nested(int depth) =>
        bytesOf(['[' * depth, r'"[[[\"[[["', ']' * depth]);
    expect(isWithinLimits(nested(32), MediaFormat.json), isTrue);
    expect(isWithinLimits(nested(33), MediaFormat.json), isFalse);
    expect(isWithinLimits(nested(500000), MediaFormat.json), isFalse);
  });

  test('a broken file never throws or hangs', () {
    final random = Random(1);
    final samples = {
      MediaFormat.png: png(9, 9, frames: 2),
      MediaFormat.jpeg: jpeg(9, 9),
      MediaFormat.gif: gif(9, 9, frames: 3),
      MediaFormat.webp: webp(9, 9, frames: 3),
      MediaFormat.avif: avif(9, 9),
      MediaFormat.json: bytesOf([r'{"a":["b\"",[]]}']),
    };
    for (final MapEntry(key: format, value: sample) in samples.entries) {
      for (var round = 0; round < 5000; round++) {
        final broken = Uint8List.fromList(
          sample.sublist(0, 1 + random.nextInt(sample.length)),
        );
        for (var i = 0; i < 3; i++) {
          broken[random.nextInt(broken.length)] = random.nextInt(256);
        }
        MediaFormat.detect(broken);
        isWithinLimits(broken, format);
      }
    }
  });
}
