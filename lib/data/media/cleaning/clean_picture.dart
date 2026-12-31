import 'dart:convert';
import 'dart:typed_data';

import 'package:obby_mobile/data/net/media_format.dart';

/// A picture without anything but its image, and whether it has to be turned to
/// stand upright, which only its metadata said.
typedef CleanPicture = ({Uint8List bytes, bool isTurned});

/// Leaves out of [picture] where, when and with what it was taken, along with
/// every other part that is not needed to draw it. Null when we do not
/// understand the file, or have no way to clean its [format].
///
/// The readers take the parts in one row, never look at how deep they lie, and
/// copy only the kinds they know.
CleanPicture? cleanPicture(Uint8List picture, MediaFormat format) {
  final reader = _Reader(picture);
  try {
    return switch (format) {
      MediaFormat.jpeg => _jpeg(reader),
      MediaFormat.png => _png(reader),
      MediaFormat.webp => _webp(reader),
      MediaFormat.gif => _gif(reader),
      _ => null,
    };
  } on _CutOff {
    return null;
  }
}

/// The file ends inside of a part.
class _CutOff implements Exception {
  const new();
}

class _Reader {
  new(this.bytes) : _data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData _data;
  int at = 0;

  bool get isAtEnd => at == bytes.length;

  Uint8List take(int length) {
    if (length > bytes.length - at) throw const _CutOff();
    return Uint8List.sublistView(bytes, at, at += length);
  }

  int byte() => take(1).single;

  int number(int offset, [Endian endian = Endian.big]) {
    if (offset + 4 > bytes.length) throw const _CutOff();
    return _data.getUint32(offset, endian);
  }
}

bool _startsWith(Uint8List part, String text) =>
    part.length >= text.length &&
    latin1.decode(Uint8List.sublistView(part, 0, text.length)) == text;

const _endOfJpeg = [0xff, 0xd9];

CleanPicture? _jpeg(_Reader reader) {
  if (reader.take(2) case [0xff, 0xd8]) {
  } else {
    return null;
  }
  final clean = BytesBuilder(copy: false)..add(const [0xff, 0xd8]);
  var isTurned = false;
  var hasImage = false;
  while (true) {
    // A picture that was cut off still shows its upper part.
    if (reader.isAtEnd && hasImage) break;
    if (reader.byte() != 0xff) return null;
    var marker = reader.byte();
    while (marker == 0xff) {
      marker = reader.byte();
    }
    // What comes after the end are further pictures, films and their metadata.
    if (marker == 0xd9) break;
    if (marker < 0xc0 || marker >= 0xd0 && marker < 0xda) return null;
    final [high, low] = reader.take(2);
    final length = (high << 8) | low;
    if (length < 2) return null;
    final content = reader.take(length - 2);
    void keep(Uint8List content) => clean
      ..add([0xff, marker, (content.length + 2) >> 8, content.length + 2 & 255])
      ..add(content);
    switch (marker) {
      // The first one can hold a small picture from before it was cropped.
      case 0xe0 when _startsWith(content, 'JFIF\x00') && content.length >= 14:
        keep(Uint8List.fromList([...content.take(12), 0, 0]));
      case 0xe1 when _startsWith(content, 'Exif\x00\x00'):
        isTurned |= _isTurned(Uint8List.sublistView(content, 6));
      case 0xe2 when _startsWith(content, 'ICC_PROFILE\x00'):
      case 0xee when _startsWith(content, 'Adobe'):
        keep(content);
      case < 0xe0:
        keep(content);
    }
    if (marker == 0xda) {
      hasImage = true;
      clean.add(_scan(reader));
    }
  }
  if (!hasImage) return null;
  clean.add(_endOfJpeg);
  return (bytes: clean.takeBytes(), isTurned: isTurned);
}

/// The image data up to the next marker.
Uint8List _scan(_Reader reader) {
  final _Reader(:bytes, at: start) = reader;
  var at = start;
  while (true) {
    at = bytes.indexOf(0xff, at);
    if (at < 0 || at + 1 == bytes.length) return reader.take(_rest(reader));
    final next = bytes[at + 1];
    if (next != 0 && (next < 0xd0 || next > 0xd7)) {
      return reader.take(at - start);
    }
    at += 2;
  }
}

int _rest(_Reader reader) => reader.bytes.length - reader.at;

/// The parts of a PNG that draw it: its image, colours, size and animation.
const _pngParts = {
  'IHDR', 'PLTE', 'IDAT', 'IEND', //
  'tRNS', 'gAMA', 'cHRM', 'sRGB', 'iCCP', 'cICP', 'sBIT', 'bKGD', 'pHYs', //
  'acTL', 'fcTL', 'fdAT',
};

CleanPicture? _png(_Reader reader) {
  final clean = BytesBuilder(copy: false)..add(reader.take(8));
  var isTurned = false;
  while (true) {
    final start = reader.at;
    final length = reader.number(start);
    reader.at += 4;
    final type = latin1.decode(reader.take(4));
    final content = reader.take(length);
    reader.take(4);
    if (type == 'eXIf') isTurned |= _isTurned(content);
    if (_pngParts.contains(type)) {
      clean.add(Uint8List.sublistView(reader.bytes, start, reader.at));
    }
    if (type == 'IEND') break;
  }
  return (bytes: clean.takeBytes(), isTurned: isTurned);
}

const _webpParts = {'VP8 ', 'VP8L', 'VP8X', 'ALPH', 'ANIM', 'ANMF', 'ICCP'};

CleanPicture? _webp(_Reader reader) {
  reader.take(12);
  final clean = BytesBuilder(copy: false);
  var isTurned = false;
  while (_rest(reader) >= 8) {
    final start = reader.at;
    final type = latin1.decode(reader.take(4));
    final length = reader.number(reader.at, Endian.little);
    reader.at += 4;
    final content = reader.take(length);
    if (length.isOdd && !reader.isAtEnd) reader.take(1);
    if (type == 'EXIF') {
      final hasName = _startsWith(content, 'Exif\x00\x00');
      isTurned |= _isTurned(Uint8List.sublistView(content, hasName ? 6 : 0));
    }
    if (!_webpParts.contains(type)) continue;
    final part = Uint8List.fromList(
      Uint8List.sublistView(reader.bytes, start, reader.at),
    );
    // Its flags say that there is metadata, which is gone now.
    if (type == 'VP8X' && content.isNotEmpty) part[8] &= ~0x0c;
    clean.add(part);
    if (length.isOdd && part.length.isOdd) clean.addByte(0);
  }
  if (clean.isEmpty) return null;
  final size = ByteData(4)..setUint32(0, clean.length + 4, Endian.little);
  return (
    bytes: Uint8List.fromList([
      ...latin1.encode('RIFF'),
      ...Uint8List.sublistView(size),
      ...latin1.encode('WEBP'),
      ...clean.takeBytes(),
    ]),
    isTurned: isTurned,
  );
}

CleanPicture? _gif(_Reader reader) {
  final clean = BytesBuilder(copy: false)..add(reader.take(13));
  int colorsOf(int flags) => flags & 0x80 == 0 ? 0 : 3 << ((flags & 7) + 1);
  clean.add(reader.take(colorsOf(reader.bytes[10])));
  while (true) {
    final start = reader.at;
    var isKept = true;
    switch (reader.byte()) {
      case 0x3b:
        clean.addByte(0x3b);
        return (bytes: clean.takeBytes(), isTurned: false);
      case 0x21:
        final label = reader.byte();
        final first = _blocks(reader);
        // Its times, and how often it runs. The others are texts.
        isKept =
            label == 0xf9 ||
            label == 0xff &&
                (_startsWith(first, 'NETSCAPE2.0') ||
                    _startsWith(first, 'ANIMEXTS1.0'));
      case 0x2c:
        final head = reader.take(9);
        reader
          ..take(colorsOf(head.last))
          ..take(1);
        _blocks(reader);
      default:
        return null;
    }
    if (isKept) {
      clean.add(Uint8List.sublistView(reader.bytes, start, reader.at));
    }
  }
}

/// Goes past a row of blocks, and returns the first.
Uint8List _blocks(_Reader reader) {
  final first = reader.take(reader.byte());
  if (first.isEmpty) return first;
  while (true) {
    final length = reader.byte();
    if (length == 0) return first;
    reader.take(length);
  }
}

/// Whether [exif] says that the picture was taken on its side, upside down or
/// in a mirror.
bool _isTurned(Uint8List exif) {
  if (exif.length < 8) return false;
  final data = ByteData.sublistView(exif);
  final endian = exif.first == 0x49 ? Endian.little : Endian.big;
  final start = data.getUint32(4, endian);
  if (start + 2 > exif.length) return false;
  final count = data.getUint16(start, endian);
  for (var i = 0; i < count; i++) {
    final entry = start + 2 + i * 12;
    if (entry + 12 > exif.length) return false;
    if (data.getUint16(entry, endian) == 0x0112) {
      final turn = data.getUint16(entry + 8, endian);
      return turn > 1 && turn <= 8;
    }
  }
  return false;
}
