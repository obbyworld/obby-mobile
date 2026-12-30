import 'dart:math';
import 'dart:typed_data';

import 'package:obby_mobile/data/net/media_format.dart';

const int _mostPixels = 40 * 1000 * 1000;
const _longestSide = 16384;
const _mostFrames = 500;
const _deepestJson = 32;

typedef ImageHeader = ({int width, int height, int frames});

/// Whether the content is safe to hand to a decoder.
bool isWithinLimits(Uint8List bytes, MediaFormat format) {
  if (format == MediaFormat.json) return _isShallowJson(bytes);
  if (format.kind != MediaKind.image) return true;
  final header = readImageHeader(bytes, format);
  return header != null &&
      header.width > 0 &&
      header.height > 0 &&
      header.width <= _longestSide &&
      header.height <= _longestSide &&
      header.width * header.height <= _mostPixels &&
      header.frames <= _mostFrames;
}

/// The size an image claims, read without decoding it. Null when the header is
/// broken or missing.
ImageHeader? readImageHeader(Uint8List bytes, MediaFormat format) {
  final data = ByteData.sublistView(bytes);
  try {
    return switch (format) {
      MediaFormat.png => _png(data),
      MediaFormat.jpeg => _jpeg(data),
      MediaFormat.gif => _gif(data),
      MediaFormat.webp => _webp(data),
      MediaFormat.avif || MediaFormat.heic => _isoImage(data),
      _ => null,
    };
  } on _BrokenHeader {
    return null;
  }
}

class _BrokenHeader implements Exception;

/// Reads that fail in a way we can catch when the file ends too early.
extension on ByteData {
  int u8(int at) => at < lengthInBytes ? getUint8(at) : throw _BrokenHeader();
  int u16(int at) =>
      at + 2 <= lengthInBytes ? getUint16(at) : throw _BrokenHeader();
  int u32(int at) =>
      at + 4 <= lengthInBytes ? getUint32(at) : throw _BrokenHeader();
  int u16le(int at) => u8(at) | u8(at + 1) << 8;
  int u24le(int at) => u16le(at) | u8(at + 2) << 16;
  int u32le(int at) => u16le(at) | u16le(at + 2) << 16;
}

int _tag(String name) => name.codeUnits.fold(0, (tag, unit) => tag << 8 | unit);

ImageHeader _png(ByteData data) {
  if (data.u32(12) != _tag('IHDR')) throw _BrokenHeader();
  var frames = 1;
  for (var at = 8; at + 8 <= data.lengthInBytes; at += data.u32(at) + 12) {
    final chunk = data.u32(at + 4);
    if (chunk == _tag('IDAT')) break;
    if (chunk == _tag('acTL')) frames = data.u32(at + 8);
  }
  return (width: data.u32(16), height: data.u32(20), frames: frames);
}

ImageHeader _jpeg(ByteData data) {
  var at = 2;
  while (true) {
    if (data.u8(at) != 0xff) throw _BrokenHeader();
    final marker = data.u8(at + 1);
    if (marker == 0xff) {
      at++;
      continue;
    }
    final isFrame =
        marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc;
    if (isFrame) {
      return (width: data.u16(at + 7), height: data.u16(at + 5), frames: 1);
    }
    if (marker == 0xd9 || marker == 0xda) throw _BrokenHeader();
    final hasNoLength = marker == 0x01 || (marker >= 0xd0 && marker <= 0xd8);
    at += 2 + (hasNoLength ? 0 : max(2, data.u16(at + 2)));
  }
}

ImageHeader _gif(ByteData data) {
  int colourTable(int flags) => flags & 0x80 == 0 ? 0 : 3 << ((flags & 7) + 1);

  int afterSubBlocks(int start) {
    var at = start;
    while (data.u8(at) != 0) {
      at += data.u8(at) + 1;
    }
    return at + 1;
  }

  var width = data.u16le(6);
  var height = data.u16le(8);
  var frames = 0;
  var at = 13 + colourTable(data.u8(10));
  while (at < data.lengthInBytes && frames <= _mostFrames) {
    final block = data.u8(at);
    if (block == 0x21) {
      at = afterSubBlocks(at + 2);
    } else if (block == 0x2c) {
      frames++;
      width = max(width, data.u16le(at + 1) + data.u16le(at + 5));
      height = max(height, data.u16le(at + 3) + data.u16le(at + 7));
      at = afterSubBlocks(at + 11 + colourTable(data.u8(at + 9)));
    } else {
      break;
    }
  }
  return (width: width, height: height, frames: frames);
}

ImageHeader _webp(ByteData data) {
  final kind = data.u32(12);
  if (kind == _tag('VP8 ')) {
    return (
      width: data.u16le(26) & 0x3fff,
      height: data.u16le(28) & 0x3fff,
      frames: 1,
    );
  }
  if (kind == _tag('VP8L')) {
    final bits = data.u32le(21);
    return (
      width: (bits & 0x3fff) + 1,
      height: (bits >> 14 & 0x3fff) + 1,
      frames: 1,
    );
  }
  if (kind != _tag('VP8X')) throw _BrokenHeader();
  var frames = 0;
  for (var at = 12; at + 8 <= data.lengthInBytes;) {
    if (data.u32(at) == _tag('ANMF')) frames++;
    final length = data.u32le(at + 4);
    at += 8 + length + (length & 1);
  }
  return (
    width: data.u24le(24) + 1,
    height: data.u24le(27) + 1,
    frames: max(1, frames),
  );
}

/// AVIF and HEIC list the size of each part in an `ispe` box near the start.
ImageHeader _isoImage(ByteData data) {
  final ispe = _tag('ispe');
  final end = min(data.lengthInBytes, 64 * 1024) - 16;
  var width = 0;
  var height = 0;
  for (var at = 0; at <= end; at++) {
    if (data.getUint8(at) != 0x69 || data.getUint32(at) != ispe) continue;
    width = max(width, data.u32(at + 8));
    height = max(height, data.u32(at + 12));
  }
  return (width: width, height: height, frames: 1);
}

bool _isShallowJson(Uint8List bytes) {
  var depth = 0;
  var isInString = false;
  for (var at = 0; at < bytes.length; at++) {
    final byte = bytes[at];
    if (isInString) {
      if (byte == 0x5c) at++;
      if (byte == 0x22) isInString = false;
    } else if (byte == 0x22) {
      isInString = true;
    } else if (byte == 0x5b || byte == 0x7b) {
      if (++depth > _deepestJson) return false;
    } else if (byte == 0x5d || byte == 0x7d) {
      depth--;
    }
  }
  return true;
}
