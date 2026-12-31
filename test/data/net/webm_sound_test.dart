import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/webm_sound.dart';

import 'sample_files.dart';

void main() {
  test('the sound a browser recorded comes out packet by packet', () {
    final sound = opusIn(
      webmSound(
        blocks: [
          webmBlock(silence),
          // One in a group, like the last block of a recording.
          webmElement(
            [0xa0],
            [
              webmElement([0xa1], [0x81, 0, 20, 0, 0xf8, 1, 2]),
              webmElement([0x9b], [20]),
            ],
          ),
        ],
      ),
    );
    expect(sound!.packets, [
      silence,
      [0xf8, 1, 2],
    ]);
    expect(sound.head.channels, 1);
    expect(sound.head.skipped, 312);
  });

  test('a recording that was cut off plays up to there', () {
    final whole = webmSound();
    final cut = Uint8List.sublistView(whole, 0, whole.length - 2);
    expect(opusIn(cut)!.packets, hasLength(99));
  });

  final head = opusHead;
  final tooLong = bytesOf([0xfb, 63, 0]);
  for (final (what, file) in <(String, Uint8List)>[
    ('nothing', Uint8List(0)),
    ('zeros', Uint8List(1000)),
    ('only a start', webmSound().sublist(0, 20)),
    ('no blocks', webmSound(blocks: [])),
    ('blocks before its track', webmSound(tracks: [])),
    (
      'a picture beside the sound',
      webmSound(
        tracks: [
          webmTrack(),
          webmTrack(number: 2, codec: 'V_VP8'),
        ],
      ),
    ),
    ('another codec', webmSound(tracks: [webmTrack(codec: 'A_VORBIS')])),
    (
      'a lock',
      webmSound(
        tracks: [
          webmTrack(
            more: [
              webmElement([0x6d, 0x80], [1]),
            ],
          ),
        ],
      ),
    ),
    (
      'blocks of a track that is not there',
      webmSound(blocks: [webmBlock(silence, track: 2)]),
    ),
    (
      'several packets in one block',
      webmSound(blocks: [webmBlock(silence, flags: 0x02)]),
    ),
    ('an empty block', webmSound(blocks: [webmBlock([])])),
    (
      'a block without its start',
      webmSound(
        blocks: [
          webmElement([0xa3], [0x81]),
        ],
      ),
    ),
    ('a packet longer than any', webmSound(blocks: [webmBlock(tooLong)])),
    (
      'a packet with no frames',
      webmSound(
        blocks: [
          webmBlock([0xfb, 0]),
        ],
      ),
    ),
    (
      'a packet larger than any',
      webmSound(blocks: [webmBlock(Uint8List(61441))]),
    ),
    (
      'less than what is skipped',
      webmSound(
        tracks: [
          webmTrack(head: head.sublist(0)..setAll(10, [255, 255])),
        ],
        blocks: [webmBlock(silence)],
      ),
    ),
    for (final (at, value) in [(0, 0), (8, 16), (9, 0), (9, 3), (18, 1)])
      (
        'a head with $value at $at',
        webmSound(tracks: [webmTrack(head: head.sublist(0)..[at] = value)]),
      ),
    (
      'a head that is cut off',
      webmSound(tracks: [webmTrack(head: head.sublist(0, 18))]),
    ),
    (
      'a size that nobody knows where we need one',
      webmSound(
        blocks: [
          webmElement([0xec], size: unknownSize, []),
          webmBlock(silence),
        ],
      ),
    ),
  ]) {
    test('a file with $what is left as it is', () {
      expect(opusIn(file), isNull);
    });
  }

  test('a size that lies ends the file there', () {
    for (final size in [
      [0x1f, 255, 255, 254],
      [0x01, 255, 255, 255, 255, 255, 255, 254],
    ]) {
      final sound = opusIn(
        webmSound(
          blocks: [
            for (var i = 0; i < 50; i++) webmBlock(silence),
            webmElement([0xa3], size: size, [0x81, 0, 0, 0, ...silence]),
            webmBlock(silence),
          ],
        ),
      );
      expect(sound!.packets, hasLength(50));
    }
  });

  test('a million elements in each other cost no more than their bytes', () {
    final nested = bytesOf([
      for (var i = 0; i < 1000000; i++) ...[0xa0, 0xff],
    ]);
    final sound = opusIn(webmSound(blocks: [webmBlock(silence), nested]));
    expect(sound!.packets, hasLength(1));
  });

  test('more packets than hours of sound have are refused', () {
    final block = webmBlock(silence);
    final blocks = Uint8List(block.length * 500001);
    for (var at = 0; at < blocks.length; at += block.length) {
      blocks.setAll(at, block);
    }
    expect(opusIn(webmSound(blocks: [blocks])), isNull);
  });

  test('no change of one byte makes us fail', () {
    final file = webmSound(blocks: [webmBlock(silence), webmBlock(silence)]);
    for (var at = 0; at < file.length; at++) {
      for (final value in [0, 1, 0x7f, 0x80, 0xa3, 0xff]) {
        if (opusIn(file.sublist(0)..[at] = value) case final sound?) {
          expect(sound.toCaf(), isNotEmpty);
          expect(sound.toOgg(), isNotEmpty);
        }
      }
    }
  });
}
