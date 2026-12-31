import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:obby_mobile/data/media/cleaning/clean_mp4.dart';
import 'package:obby_mobile/data/media/cleaning/clean_picture.dart';
import 'package:obby_mobile/data/media/cleaning/clean_webm.dart';
import 'package:obby_mobile/data/media/cleaning/film.dart';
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
/// Throws an [UncleanFile] for a picture or a film that we do not understand,
/// which then stays as it was.
Future<MediaFormat?> cleanFile(File copy) async {
  final head = _headOf(copy);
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
      return formatOf(copy);
    case MediaKind.document || MediaKind.data || null:
      return _isPicture(copy, head) ? throw const UncleanFile() : format;
  }
}

/// We cannot tell what the metadata of a picture or a film says.
class UncleanFile implements Exception {
  const new();
}

/// What a file is, whatever its name says.
MediaFormat? formatOf(File file) => MediaFormat.detect(_headOf(file));

Uint8List _headOf(File file) {
  final open = file.openSync();
  try {
    return open.readSync(MediaFormat.headLength);
  } finally {
    open.closeSync();
  }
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
    final format = formatOf(copy);
    if (isDone == true && format != null) return format;
  } on PlatformException {
    // We say the same about a picture that the system cannot open.
  }
  throw const UncleanFile();
}

Future<bool> _edit(File copy, bool Function(Film film) clean) {
  final path = copy.path;
  return _besideUi(() {
    final film = File(path).openSync(mode: FileMode.append);
    try {
      return clean(Film(film, isTrial: true)) && clean(Film(film));
    } finally {
      film.closeSync();
    }
  });
}

Future<T> _besideUi<T>(T Function() work) => Isolate.run(() {
  installNetworkGuard();
  return work();
});

/// Where the files of cameras have which letters, when we cannot clean them.
/// Their names have no type that we could look up.
const _camerasOnly = [
  (0, 'FUJIFILMCCD-RAW'),
  (0, 'FOVb'),
  (0, '\x00MRM'),
  (4, 'ftypcrx'),
  (4, 'jP  '),
  (4, 'JXL '),
  (8, 'AVI '),
  (0, '\x00\x00\x01\xba'),
  (0, '\x30\x26\xb2\x75'),
];

/// Whether a file of a kind that we do not open is a picture or a film.
bool _isPicture(File file, Uint8List head) {
  final start = latin1.decode(head);
  final isBinary = head.contains(0);
  // The original photos of most cameras are built like TIFF.
  if (isBinary && (start.startsWith('II') || start.startsWith('MM')) ||
      _camerasOnly.any(
        (it) => start.startsWith(it.$2, min(it.$1, start.length)),
      )) {
    return true;
  }
  final type = lookupMimeType(file.path, headerBytes: head) ?? '';
  // TypeScript has the same ending as the films of camcorders.
  if (type == 'video/mp2t') return isBinary;
  return type.startsWith('image/') || type.startsWith('video/');
}
