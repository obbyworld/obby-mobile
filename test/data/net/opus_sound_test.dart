import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/opus_sound.dart';

import 'sample_files.dart';

OpusSound _sound(List<List<int>> packets) => OpusSound.of(
  OpusHead.parse(opusHead)!,
  [for (final packet in packets) Uint8List.fromList(packet)],
)!;

/// The chunks of a CAF file by name.
Map<String, Uint8List> _chunksOf(Uint8List caf) {
  final data = ByteData.sublistView(caf);
  final chunks = <String, Uint8List>{};
  for (var at = 8; at < caf.length;) {
    final size = data.getUint64(at + 4);
    chunks[ascii.decode(Uint8List.sublistView(caf, at, at + 4))] =
        Uint8List.sublistView(caf, at + 12, at + 12 + size);
    at += 12 + size;
  }
  return chunks;
}

typedef _Page = ({int flags, int samples, int number, List<Uint8List> packets});

List<_Page> _pagesOf(Uint8List ogg) {
  final data = ByteData.sublistView(ogg);
  final pages = <_Page>[];
  for (var at = 0; at < ogg.length;) {
    expect(ascii.decode(Uint8List.sublistView(ogg, at, at + 4)), 'OggS');
    final count = ogg[at + 26];
    final packets = <Uint8List>[];
    var start = at + 27 + count;
    var length = 0;
    for (final part in Uint8List.sublistView(ogg, at + 27, start)) {
      length += part;
      if (part == 255) continue;
      packets.add(Uint8List.sublistView(ogg, start, start += length));
      length = 0;
    }
    expect(length, 0, reason: 'each packet ends in its page');
    pages.add((
      flags: ogg[at + 5],
      samples: data.getUint64(at + 6, Endian.little),
      number: data.getUint32(at + 18, Endian.little),
      packets: packets,
    ));
    at = start;
  }
  return pages;
}

void main() {
  test('a CAF file says how long each packet is, and holds all of them', () {
    final long = List.filled(300, 1)..[0] = 0xf8;
    final chunks = _chunksOf(_sound([silence, long]).toCaf());
    expect(chunks.keys, ['desc', 'pakt', 'data']);

    final about = ByteData.sublistView(chunks['desc']!);
    expect(about.getFloat64(0), 48000);
    expect(about.getUint32(20), 960, reason: 'samples in each packet');
    expect(about.getUint32(24), 1, reason: 'channels');

    final table = ByteData.sublistView(chunks['pakt']!);
    expect(table.getUint64(0), 2);
    expect(table.getUint64(8), 2 * 960 - 312);
    expect(table.getUint32(16), 312);
    // 300 is more than seven bits hold.
    expect(chunks['pakt']!.sublist(24), [3, 0x82, 0x2c]);
    expect(chunks['data'], [0, 0, 0, 0, ...silence, ...long]);
  });

  test('packets of several lengths say theirs one by one', () {
    final chunks = _chunksOf(
      _sound([
        silence,
        [0xf0, 1],
      ]).toCaf(),
    );
    expect(ByteData.sublistView(chunks['desc']!).getUint32(20), 0);
    expect(chunks['pakt']!.sublist(24), [3, 0x87, 0x40, 2, 0x83, 0x60]);
  });

  test('an Ogg file starts with its head and ends with its length', () {
    final packets = [
      for (var i = 0; i < 1000; i++) [...silence, i & 255],
      List.filled(255, 7)..[0] = 0xf8,
      List.filled(1000, 7)..[0] = 0xf8,
    ];
    final pages = _pagesOf(_sound(packets).toOgg());
    expect(pages.first.flags, 2);
    expect(pages.first.packets, [opusHead]);
    expect(ascii.decode(pages[1].packets.single.sublist(0, 8)), 'OpusTags');
    expect(
      [for (final page in pages) page.number],
      [for (var i = 0; i < pages.length; i++) i],
    );
    expect(pages.expand((page) => page.packets).skip(2), packets);
    expect(pages.last.flags, 4);
    expect(pages.last.samples, 1002 * 960);
  });

  test('a page has the checksum that players expect', () {
    final page = _sound([silence]).toOgg();
    expect(page.sublist(22, 26), [28, 159, 245, 217]);
  });
}
