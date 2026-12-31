import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show ImageDescriptor, ImmutableBuffer, Size;

import 'package:obby_mobile/data/net/decoding_room.dart';
import 'package:obby_mobile/data/net/media_format.dart';

const _longestSide = 16384;
const _deepestJson = 32;

/// Whether the content is safe to hand to a decoder. The decoder tells us the
/// size of most images before it does any work, so those pass here.
bool isWithinLimits(Uint8List bytes, MediaFormat format) => switch (format) {
  MediaFormat.json => _isShallowJson(bytes),
  // Android decodes these before it tells us their size.
  MediaFormat.avif || MediaFormat.heic => switch (claimedSizeOf(bytes)) {
    Size(:final width, :final height) => width * height <= mostPixelsOf(format),
    null => false,
  },
  _ => true,
};

/// How large a picture is shown at its full size, or null when this device
/// cannot open it.
Future<Size?> pictureSizeOf(Uint8List bytes) async {
  final buffer = await ImmutableBuffer.fromUint8List(bytes);
  try {
    final picture = await ImageDescriptor.encoded(buffer);
    final size = Size(picture.width.toDouble(), picture.height.toDouble());
    picture.dispose();
    return size.isEmpty ? null : size;
  } on Exception {
    return null;
  } finally {
    buffer.dispose();
  }
}

/// How large an AVIF or HEIC image says it is, or null when that makes no
/// sense. Each part has its size in an `ispe` box, inside `meta`.
Size? claimedSizeOf(Uint8List bytes) {
  const ispe = 0x69737065;
  var width = 0;
  var height = 0;
  for (final meta in _boxesOf(bytes, type: 0x6d657461)) {
    final data = ByteData.sublistView(meta);
    for (var at = 0; at + 16 <= meta.length; at++) {
      if (meta[at] != 0x69 || data.getUint32(at) != ispe) continue;
      width = max(width, data.getUint32(at + 8));
      height = max(height, data.getUint32(at + 12));
    }
  }
  return width > 0 &&
          height > 0 &&
          width <= _longestSide &&
          height <= _longestSide
      ? Size(width.toDouble(), height.toDouble())
      : null;
}

/// The outer boxes of [type]. The pixels sit in another one, which is most of
/// the file.
Iterable<Uint8List> _boxesOf(Uint8List bytes, {required int type}) sync* {
  final data = ByteData.sublistView(bytes);
  var at = 0;
  while (at + 16 <= bytes.length) {
    final size = switch (data.getUint32(at)) {
      0 => bytes.length - at,
      1 => data.getUint64(at + 8),
      final size => size,
    };
    if (size < 8) return;
    final end = size > bytes.length - at ? bytes.length : at + size;
    if (data.getUint32(at + 4) == type) {
      yield Uint8List.sublistView(bytes, at, end);
    }
    at = end;
  }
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
