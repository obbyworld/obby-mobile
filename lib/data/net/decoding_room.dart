import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:ui' show Size;

import 'package:obby_mobile/data/net/media_format.dart';

/// What the pictures that are decoded at the same time may take together. A
/// photo of 12 megapixels in HEIC has to fit.
const int _mostBytes = 160 * 1000 * 1000;
const int _mostPixels = 40 * 1000 * 1000;

/// Measured with pictures of 12 to 40 megapixels that we asked for at a small
/// size. Only JPEG and some WebP files are scaled while they are decoded, and a
/// progressive JPEG still takes this much.
int _bytesPerPixel(MediaFormat format) => switch (format) {
  MediaFormat.jpeg => 3,
  MediaFormat.avif || MediaFormat.heic => 12,
  _ => 4,
};

int mostPixelsOf(MediaFormat format) =>
    min(_mostPixels, _mostBytes ~/ _bytesPerPixel(format));

/// Lets pictures be decoded side by side while there is memory for that, and
/// one after the other when they are large.
final class DecodingRoom {
  int _free = _mostBytes;
  final _waiting = Queue<({int bytes, Completer<void> turn})>();

  /// Runs [decode] when there is room for a picture of [size]. One of unknown
  /// size gets all of it.
  Future<T> run<T>(
    MediaFormat format,
    Size? size,
    Future<T> Function() decode,
  ) async {
    final bytes = size == null
        ? _mostBytes
        : min(
            _mostBytes,
            (size.width * size.height).round() * _bytesPerPixel(format),
          );
    final turn = Completer<void>();
    _waiting.add((bytes: bytes, turn: turn));
    _next();
    await turn.future;
    try {
      return await decode();
    } finally {
      _free += bytes;
      _next();
    }
  }

  void _next() {
    while (_waiting.isNotEmpty && _waiting.first.bytes <= _free) {
      final (:bytes, :turn) = _waiting.removeFirst();
      _free -= bytes;
      turn.complete();
    }
  }
}
