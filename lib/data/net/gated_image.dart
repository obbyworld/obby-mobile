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

/// A picture this large takes 32 MB of memory.
const int _mostDecodedPixels = 8 * 1000 * 1000;

/// The longest side of a picture that is shown on its own. Some graphics chips
/// draw nothing larger.
const mostSideAlone = 8192;

/// Opens [picture] scaled down to [longestSide], and to no more than it takes
/// to fill [covering].
///
/// Everything that decodes a [GatedFile] has to come through here: a small file
/// can claim a size that fills the memory, and the engine keeps the frames of a
/// moving picture at full size.
Future<ui.Codec> openPicture(
  GatedFile picture,
  ImageDecoderCallback decode, {
  required int longestSide,
  Size? covering,
}) async {
  var pixels = 0;
  final codec = await decode(
    await ui.ImmutableBuffer.fromFilePath(picture.file.path),
    getTargetSize: (width, height) {
      pixels = width * height;
      if (pixels > mostPixels) throw const GateException(GateFailure.tooLarge);
      final scale = [
        1.0,
        longestSide / max(width, height),
        sqrt(_mostDecodedPixels / pixels),
        if (covering != null)
          max(covering.width / width, covering.height / height),
      ].reduce(min);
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

/// A picture the [gate] fetches, for as long as something shows it. It decodes
/// to the size [openPicture] allows, so a picture from a stranger cannot fill
/// the memory.
@immutable
final class GatedImage extends ImageProvider<GatedImage> {
  const new(
    this.url, {
    required this.gate,
    required this.longestSide,
    this.covering,
  });

  final TrustedUrl url;
  final Gate gate;
  final int longestSide;
  final Size? covering;

  @override
  Future<GatedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(GatedImage key, ImageDecoderCallback decode) =>
      _GatedCompleter(_Load(key), decode);

  @override
  bool operator ==(Object other) =>
      other is GatedImage &&
      other.url == url &&
      other.gate == gate &&
      other.longestSide == longestSide &&
      other.covering == covering;

  @override
  int get hashCode => Object.hash(url, gate, longestSide, covering);
}

class _Load {
  new(this.image);

  final GatedImage image;
  final progress = StreamController<ImageChunkEvent>();
  bool isOver = false;
  bool _isFetched = false;
  bool _isLeft = false;

  void leave() {
    _isLeft = true;
    if (!_isFetched) image.gate.leave(image.url);
  }

  Future<ui.Codec> run(ImageDecoderCallback decode) async {
    try {
      final file = await image.gate
          .fetch(image.url, onProgress: _tell)
          .whenComplete(() => _isFetched = true);
      if (_isLeft) return await _nothing;
      return await openPicture(
        file,
        decode,
        longestSide: image.longestSide,
        covering: image.covering,
      );
    } on Exception {
      if (_isLeft) return await _nothing;
      // The image cache would keep the failure for as long as the app runs.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(image));
      rethrow;
    } finally {
      isOver = true;
      unawaited(progress.close());
    }
  }

  void _tell(int received, int? total) {
    if (_isLeft) return;
    progress.add(
      ImageChunkEvent(
        cumulativeBytesLoaded: received,
        expectedTotalBytes: total,
      ),
    );
  }

  static Future<ui.Codec> get _nothing => Completer<ui.Codec>().future;
}

/// Stops the load once nothing on the screen waits for the picture.
class _GatedCompleter extends MultiFrameImageStreamCompleter {
  new(this._load, ImageDecoderCallback decode)
    : super(
        codec: _load.run(decode),
        chunkEvents: _load.progress.stream,
        scale: 1,
      );

  final _Load _load;
  int _listeners = 0;

  @override
  void addListener(ImageStreamListener listener) {
    _listeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(ImageStreamListener listener) {
    super.removeListener(listener);
    _listeners--;
    if (_load.isOver) return;
    if (_listeners == 0) _load.leave();
    // The image cache listens as well until the picture is here.
    if (_listeners == 1) {
      PaintingBinding.instance.imageCache.evict(_load.image);
    }
  }
}
