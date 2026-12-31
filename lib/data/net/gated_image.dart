import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:obby_mobile/data/net/decoding_room.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/data/net/media_format.dart';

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
/// can claim a size that fills the memory, most formats are decoded in full
/// before they are scaled, and the engine keeps the frames of a moving picture
/// at full size.
Future<ui.Codec> openPicture(
  GatedFile picture, {
  required DecodingRoom room,
  required int longestSide,
  Size? covering,
}) async {
  final GatedFile(:file, :format, :size) = picture;
  // Android decodes some formats before it tells us their size.
  if (size != null && size.width * size.height > mostPixelsOf(format)) {
    throw const GateException(GateFailure.tooLarge);
  }
  final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
  try {
    final source = await room.run(
      format,
      size,
      () => ui.ImageDescriptor.encoded(buffer),
    );
    _RoomyCodec? opened;
    try {
      final ui.ImageDescriptor(:width, :height) = source;
      final pixels = width * height;
      if (pixels > mostPixelsOf(format)) {
        throw const GateException(GateFailure.tooLarge);
      }
      final scale = [
        1.0,
        longestSide / max(width, height),
        sqrt(_mostDecodedPixels / pixels),
        if (covering != null)
          max(covering.width / width, covering.height / height),
      ].reduce(min);
      final codec = await source.instantiateCodec(
        targetWidth: max(1, (width * scale).round()),
        targetHeight: max(1, (height * scale).round()),
      );
      if (codec.frameCount > _mostFrames ||
          (codec.frameCount > 1 && pixels > _mostMovingPixels)) {
        codec.dispose();
        throw const GateException(GateFailure.tooLarge);
      }
      return opened = _RoomyCodec(codec, source, room, format, size);
    } finally {
      if (opened == null) source.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

/// Decodes a frame when there is room for it.
class _RoomyCodec implements ui.Codec {
  new(this._codec, this._source, this._room, this._format, this._size);

  final ui.Codec _codec;
  ui.ImageDescriptor? _source;
  final DecodingRoom _room;
  final MediaFormat _format;
  final Size? _size;
  bool _isDecoding = false;
  final _disposed = Completer<Null>();

  @override
  int get frameCount => _codec.frameCount;

  @override
  int get repetitionCount => _codec.repetitionCount;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    final frame = await _room.run(_format, _size, _decode);
    return frame ?? await Completer<ui.FrameInfo>().future;
  }

  /// Null when nobody waits for the picture any more.
  Future<ui.FrameInfo?> _decode() async {
    if (_disposed.isCompleted) return null;
    _isDecoding = true;
    try {
      return await Future.any([
        _nextFrame(),
        // The engine can forget to answer for a moving picture that we dispose.
        if (frameCount > 1) _disposed.future,
      ]);
    } finally {
      _isDecoding = false;
      _disposeSource();
    }
  }

  Future<ui.FrameInfo?> _nextFrame() async {
    final frame = await _codec.getNextFrame();
    if (!_disposed.isCompleted) return frame;
    frame.image.dispose();
    return null;
  }

  /// It holds what the decoder needed until it is disposed, which can be as
  /// much as the whole picture.
  void _disposeSource() {
    _source?.dispose();
    _source = null;
  }

  @override
  void dispose() {
    _disposed.complete();
    _codec.dispose();
    if (!_isDecoding) _disposeSource();
  }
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
  ImageStreamCompleter loadImage(GatedImage key, ImageDecoderCallback decode) {
    gate.onDecode(url, key);
    return _GatedCompleter(_Load(key));
  }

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
  _ShownCodec? _codec;

  void leave() {
    _isLeft = true;
    if (!_isFetched) image.gate.leave(image.url);
  }

  Future<ui.Codec> run() async {
    try {
      final file = await image.gate
          .fetch(image.url, onProgress: _tell)
          .whenComplete(() => _isFetched = true);
      if (_isLeft) return await _nothing;
      final codec = _codec = _ShownCodec(
        await openPicture(
          file,
          room: image.gate.room,
          longestSide: image.longestSide,
          covering: image.covering,
        ),
      );
      if (!_isLeft) return codec;
      codec.dispose();
      return await _nothing;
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

/// The framework keeps the frame that it shows next, and drops it without
/// giving it back when the picture leaves the screen. So we do that.
class _ShownCodec implements ui.Codec {
  new(this._codec);

  final ui.Codec _codec;
  ui.FrameInfo? _next;

  @override
  int get frameCount => _codec.frameCount;

  @override
  int get repetitionCount => _codec.repetitionCount;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    onNextTaken();
    final frame = await _codec.getNextFrame();
    // A picture that pauses and goes on asks again before the first is here.
    _next?.image.dispose();
    return _next = frame;
  }

  /// The framework gives this frame back itself.
  void onNextTaken() => _next = null;

  @override
  void dispose() {
    _codec.dispose();
    _next?.image.dispose();
    _next = null;
  }
}

/// Stops the load once nothing on the screen waits for the picture.
class _GatedCompleter extends MultiFrameImageStreamCompleter {
  new(this._load)
    : super(codec: _load.run(), chunkEvents: _load.progress.stream, scale: 1);

  final _Load _load;
  int _listeners = 0;

  @override
  void setImage(ImageInfo image) {
    _load._codec?.onNextTaken();
    super.setImage(image);
  }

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
