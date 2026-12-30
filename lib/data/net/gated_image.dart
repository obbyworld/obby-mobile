import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:obby_mobile/data/net/content_limits.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';

const _mostFrames = 500;
const int _mostMovingPixels = 4 * 1000 * 1000;

/// Opens [picture] scaled down to [longestSide].
///
/// Everything that decodes a [GatedFile] has to come through here: a small file
/// can claim a size that fills the memory, and the engine keeps the frames of a
/// moving picture at full size.
Future<ui.Codec> openPicture(
  GatedFile picture,
  ImageDecoderCallback decode, {
  required int longestSide,
}) async {
  var pixels = 0;
  final codec = await decode(
    await ui.ImmutableBuffer.fromFilePath(picture.file.path),
    getTargetSize: (width, height) {
      pixels = width * height;
      if (pixels > mostPixels) throw const GateException(GateFailure.tooLarge);
      final scale = min(1, longestSide / max(width, height));
      return ui.TargetImageSize(
        width: max(1, (width * scale).round()),
        height: max(1, (height * scale).round()),
      );
    },
  );
  final isMoving = codec.frameCount > 1;
  if (codec.frameCount > _mostFrames ||
      (isMoving && pixels > _mostMovingPixels)) {
    codec.dispose();
    throw const GateException(GateFailure.tooLarge);
  }
  return codec;
}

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
      return await openPicture(
        await gate.fetch(url),
        decode,
        longestSide: longestSide,
      );
    } on Exception {
      // The image cache would keep the failure for as long as the app runs.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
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
