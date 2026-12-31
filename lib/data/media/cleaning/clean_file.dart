import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:obby_mobile/data/media/cleaning/clean_mp4.dart';
import 'package:obby_mobile/data/media/cleaning/clean_picture.dart';
import 'package:obby_mobile/data/media/cleaning/clean_webm.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/data/net/network_guard.dart';

const _pictures = OptionalMethodChannel('world.obby.mobile/pictures');

/// The largest file that we read as a whole.
const int _largestPicture = 64 << 20;

/// Takes out of our own [copy] of a file where, when and with what it was
/// taken, and returns what it is now. A photo that lies on its side comes out
/// upright, since only its metadata said so, and one that most apps cannot open
/// comes out as JPEG.
///
/// Throws an [UncleanFile] for a picture or a film that we do not understand.
Future<MediaFormat?> cleanFile(File copy) async {
  final head = await _headOf(copy);
  final format = MediaFormat.detect(head);
  switch (format?.kind) {
    case MediaKind.image:
      if (await copy.length() > _largestPicture) throw const UncleanFile();
      return await _cleanPicture(copy, format!) ??
          await _cleanPicture(copy, await _redraw(copy)) ??
          (throw const UncleanFile());
    case MediaKind.video || MediaKind.audio:
      final isClean = switch (format!) {
        MediaFormat.mp4 ||
        MediaFormat.mov ||
        MediaFormat.m4a => await _edit(copy, cleanMp4),
        MediaFormat.webm => await _edit(copy, cleanWebm),
        _ => true,
      };
      if (!isClean) throw const UncleanFile();
      // A MOV can be an MP4 now.
      return MediaFormat.detect(await _headOf(copy));
    case MediaKind.document || MediaKind.data || null:
      return _isPicture(copy, head) ? throw const UncleanFile() : format;
  }
}

/// We cannot tell what the metadata of a picture or a film says.
class UncleanFile implements Exception {
  const new();
}

Future<Uint8List> _headOf(File file) async {
  final head = BytesBuilder();
  await file.openRead(0, MediaFormat.headLength).forEach(head.add);
  return head.takeBytes();
}

/// Null when the system has to draw the picture again first.
Future<MediaFormat?> _cleanPicture(File copy, MediaFormat format) {
  final path = copy.path;
  return _besideUi(() {
    final file = File(path);
    final clean = cleanPicture(file.readAsBytesSync(), format);
    if (clean == null || clean.isTurned) return null;
    file.writeAsBytesSync(clean.bytes, flush: true);
    return format;
  });
}

/// Lets the system write the picture upright, as PNG if one can see through it.
Future<MediaFormat> _redraw(File copy) async {
  try {
    final isDone = await _pictures.invokeMethod<bool>('redraw', copy.path);
    final format = MediaFormat.detect(await _headOf(copy));
    if (isDone == true && format != null) return format;
  } on PlatformException {
    // We say the same about a picture that the system cannot open.
  }
  throw const UncleanFile();
}

Future<bool> _edit(File copy, bool Function(RandomAccessFile film) clean) {
  final path = copy.path;
  return _besideUi(() {
    final film = File(path).openSync(mode: FileMode.append);
    try {
      return clean(film);
    } finally {
      film.closeSync();
    }
  });
}

Future<T> _besideUi<T>(T Function() work) => Isolate.run(() {
  installNetworkGuard();
  return work();
});

/// Whether a file of a kind that we do not open is a picture or a film. The
/// original files of cameras are all built like TIFF.
bool _isPicture(File file, Uint8List head) {
  if (head case [0x49, 0x49, 0x2a, 0, ...] || [0x4d, 0x4d, 0, 0x2a, ...]) {
    return true;
  }
  final type = lookupMimeType(file.path, headerBytes: head) ?? '';
  return type.startsWith('image/') || type.startsWith('video/');
}
