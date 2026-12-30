import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:obby_mobile/data/net/gate.dart';

/// A picture the [gate] fetches. It decodes to at most [longestSide] pixels,
/// so a picture from a stranger cannot fill the memory.
@immutable
final class GatedImage extends ImageProvider<GatedImage> {
  const new(this.url, {required this.gate, required this.longestSide});

  final TrustedUrl url;
  final Gate gate;
  final int longestSide;

  @override
  Future<GatedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(GatedImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      final fetched = await gate.fetch(url).file;
      final buffer = await ui.ImmutableBuffer.fromFilePath(fetched.file.path);
      return await decode(buffer, getTargetSize: _fit);
    } on Exception {
      // The image cache would keep the failure for as long as the app runs.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  ui.TargetImageSize _fit(int width, int height) {
    final scale = min(1, longestSide / max(width, height));
    return ui.TargetImageSize(
      width: max(1, (width * scale).round()),
      height: max(1, (height * scale).round()),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GatedImage &&
      other.url == url &&
      other.gate == gate &&
      other.longestSide == longestSide;

  @override
  int get hashCode => Object.hash(url, gate, longestSide);
}
