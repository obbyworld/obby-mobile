import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:share_plus/share_plus.dart';

/// What came of giving a picture to the system.
enum HandOver { done, notAllowed, failed }

/// Puts [picture] into the photos of the device.
Future<HandOver> savePicture(GatedFile picture, String name) async {
  try {
    if (!await Gal.requestPermission()) return HandOver.notAllowed;
    await _withNamedCopy(picture, name, Gal.putImage);
    return HandOver.done;
  } on GalException catch (error) {
    return error.type == GalExceptionType.permissionDenied
        ? HandOver.notAllowed
        : HandOver.failed;
  } on PlatformException {
    return HandOver.failed;
  } on FileSystemException {
    return HandOver.failed;
  }
}

/// Lets the reader pick an app for [picture]. A tablet points at [from].
Future<HandOver> sharePicture(
  GatedFile picture,
  String name, {
  required Rect from,
}) async {
  try {
    await _withNamedCopy(
      picture,
      name,
      (path) => SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: 'image/${picture.format.name}')],
          sharePositionOrigin: from,
        ),
      ),
    );
    return HandOver.done;
  } on PlatformException {
    return HandOver.failed;
  } on FileSystemException {
    return HandOver.failed;
  }
}

/// Puts [picture] on the clipboard. The clipboard decodes it at full size, so
/// it gets the pixels we decoded within our own limits.
Future<HandOver> copyPicture(GatedFile picture) async {
  try {
    final codec = await openPicture(
      picture,
      PaintingBinding.instance.instantiateImageCodecWithSize,
      longestSide: mostSideAlone,
    );
    final ByteData? png;
    try {
      final image = (await codec.getNextFrame()).image;
      png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
    } finally {
      codec.dispose();
    }
    if (png == null) return HandOver.failed;
    await Pasteboard.writeImage(png.buffer.asUint8List());
    return HandOver.done;
    // The engine throws a plain exception for what it cannot decode.
  } on Exception {
    return HandOver.failed;
  }
}

/// Apps show the name of the file they get, and ours are named by a hash.
Future<void> _withNamedCopy(
  GatedFile picture,
  String name,
  Future<void> Function(String path) use,
) async {
  final folder = await Directory.systemTemp.createTemp('hand_over');
  try {
    final copy = await picture.file.copy(
      '${folder.path}/${safeFileName(name, picture.format)}',
    );
    await use(copy.path);
  } finally {
    await folder.delete(recursive: true);
  }
}

/// Sixty of the longest characters still fit where a name has 255 bytes.
const _longestStem = 60;

/// The [name] that a stranger gave a file, made safe for a folder and with the
/// ending of what it really is.
String safeFileName(String name, MediaFormat format) {
  final clean = removeHidden(name).replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
  final dot = clean.lastIndexOf('.');
  final stem = (dot < 0 ? clean : clean.substring(0, dot))
      .replaceFirst(RegExp(r'^[.\s]+'), '')
      .trimRight();
  final short = String.fromCharCodes(stem.runes.take(_longestStem));
  final ending = format == MediaFormat.jpeg ? 'jpg' : format.name;
  return '${short.isEmpty ? 'image' : short}.$ending';
}
