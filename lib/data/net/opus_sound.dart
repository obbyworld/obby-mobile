import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

const _rate = 48000;

/// The samples of the longest packet, which is 120 ms.
const _mostSamples = 5760;

/// More than the largest packet needs, and it fits into one page of Ogg.
const _mostPacketBytes = 61440;

/// What a decoder has to know before the first packet.
final class OpusHead {
  const new _(this.bytes, {required this.channels, required this.skipped});

  /// Null for anything but one or two plain channels.
  static OpusHead? parse(Uint8List bytes) {
    if (bytes.length < _length ||
        latin1.decode(Uint8List.sublistView(bytes, 0, 8)) != 'OpusHead' ||
        bytes[8] >> 4 != 0 ||
        !const {1, 2}.contains(bytes[9]) ||
        bytes[18] != 0) {
      return null;
    }
    return OpusHead._(
      Uint8List.sublistView(bytes, 0, _length),
      channels: bytes[9],
      skipped: bytes[10] | bytes[11] << 8,
    );
  }

  static const _length = 19;

  final Uint8List bytes;
  final int channels;

  /// The samples at the start that nobody should hear.
  final int skipped;
}

/// Opus packets without a file around them.
final class OpusSound {
  const new _(this.head, this.packets, this._samples, this._total);

  /// Null when a packet cannot be right, or when there is nothing to hear.
  static OpusSound? of(OpusHead head, List<Uint8List> packets) {
    final samples = Uint16List(packets.length);
    var total = 0;
    for (final (index, packet) in packets.indexed) {
      final length = _samplesOf(packet);
      if (length == null) return null;
      samples[index] = length;
      total += length;
    }
    return total <= head.skipped
        ? null
        : OpusSound._(head, packets, samples, total);
  }

  final OpusHead head;
  final List<Uint8List> packets;

  /// How long each packet is.
  final Uint16List _samples;
  final int _total;

  /// Its first byte tells how long the frames in [packet] are, and how many.
  static int? _samplesOf(Uint8List packet) {
    if (packet.isEmpty || packet.length > _mostPacketBytes) return null;
    final kind = packet[0] >> 3;
    final frame = switch (kind) {
      < 12 => const [480, 960, 1920, 2880][kind & 3],
      < 16 => const [480, 960][kind & 1],
      _ => 120 << (kind & 3),
    };
    final frames = switch (packet[0] & 3) {
      0 => 1,
      1 || 2 => 2,
      _ => packet.length < 2 ? 0 : packet[1] & 0x3f,
    };
    final samples = frame * frames;
    return samples == 0 || samples > _mostSamples ? null : samples;
  }

  /// The file that Apple's players read on every version we support.
  Uint8List toCaf() {
    final perPacket = _samples.every((it) => it == _samples.first)
        ? _samples.first
        : 0;
    final sizes = BytesBuilder();
    for (final (index, packet) in packets.indexed) {
      sizes.add(_cafNumber(packet.length));
      if (perPacket == 0) sizes.add(_cafNumber(_samples[index]));
    }
    final bytes = packets.fold(0, (sum, packet) => sum + packet.length);
    final file = BytesBuilder()
      ..add(ascii.encode('caff'))
      ..add(_big(2, [1, 0]))
      ..add(ascii.encode('desc'))
      ..add(_big(8, [32]))
      ..add((ByteData(8)..setFloat64(0, _rate.toDouble())).buffer.asUint8List())
      ..add(ascii.encode('opus'))
      ..add(_big(4, [0, 0, perPacket, head.channels, 0]))
      ..add(ascii.encode('pakt'))
      ..add(_big(8, [24 + sizes.length, packets.length, _total - head.skipped]))
      ..add(_big(4, [head.skipped, 0]))
      ..add(sizes.takeBytes())
      ..add(ascii.encode('data'))
      ..add(_big(8, [4 + bytes]))
      ..add(_big(4, [0]));
    packets.forEach(file.add);
    return file.takeBytes();
  }

  /// The file that Android's player knows the length of, and can seek in.
  Uint8List toOgg() {
    final tags = BytesBuilder()
      ..add(ascii.encode('OpusTags'))
      ..add(_little(4, [0, 0]));
    final file = BytesBuilder()
      ..add(_oggPage([head.bytes], number: 0, flags: 2, samples: 0))
      ..add(_oggPage([tags.takeBytes()], number: 1, flags: 0, samples: 0));
    var page = <Uint8List>[];
    var number = 2;
    var parts = 0;
    var samples = 0;
    for (final (index, packet) in packets.indexed) {
      page.add(packet);
      parts += _partsOf(packet);
      samples += _samples[index];
      final isLast = index == packets.length - 1;
      if (!isLast && parts + _partsOf(packets[index + 1]) <= 255) continue;
      file.add(
        _oggPage(
          page,
          number: number++,
          flags: isLast ? 4 : 0,
          samples: samples,
        ),
      );
      page = [];
      parts = 0;
    }
    return file.takeBytes();
  }
}

/// Seven bits in each byte, and the first bit says that another one follows.
Uint8List _cafNumber(int value) {
  final bytes = [value & 0x7f];
  for (var rest = value >> 7; rest > 0; rest >>= 7) {
    bytes.insert(0, rest & 0x7f | 0x80);
  }
  return Uint8List.fromList(bytes);
}

/// Ogg counts a packet in parts of 255 bytes, and a shorter one ends it.
int _partsOf(Uint8List packet) => packet.length ~/ 255 + 1;

Uint8List _oggPage(
  List<Uint8List> packets, {
  required int number,
  required int flags,
  required int samples,
}) {
  final builder = BytesBuilder()
    ..add(ascii.encode('OggS'))
    ..add([0, flags])
    ..add(_little(8, [samples]))
    ..add(_little(4, [1, number, 0]))
    ..addByte(packets.fold(0, (sum, packet) => sum + _partsOf(packet)));
  for (final packet in packets) {
    for (var left = packet.length; left >= 0; left -= 255) {
      builder.addByte(min(left, 255));
    }
  }
  packets.forEach(builder.add);
  final page = builder.takeBytes();
  ByteData.sublistView(page).setUint32(22, _oggChecksum(page), Endian.little);
  return page;
}

int _oggChecksum(Uint8List page) {
  var sum = 0;
  for (final byte in page) {
    sum = (sum << 8) & 0xffffffff ^ _checksums[sum >> 24 ^ byte];
  }
  return sum;
}

final _checksums = Uint32List.fromList([
  for (var byte = 0; byte < 256; byte++)
    Iterable<int>.generate(8).fold(
      byte << 24,
      (sum, _) =>
          (sum << 1 ^ (sum & 0x80000000 == 0 ? 0 : 0x04c11db7)) & 0xffffffff,
    ),
]);

Uint8List _big(int length, List<int> values) =>
    _numbers(length, values, Endian.big);

Uint8List _little(int length, List<int> values) =>
    _numbers(length, values, Endian.little);

Uint8List _numbers(int length, List<int> values, Endian endian) {
  final data = ByteData(length * values.length);
  for (final (index, value) in values.indexed) {
    final at = index * length;
    switch (length) {
      case 2:
        data.setUint16(at, value, endian);
      case 4:
        data.setUint32(at, value, endian);
      default:
        data.setUint64(at, value, endian);
    }
  }
  return data.buffer.asUint8List();
}
