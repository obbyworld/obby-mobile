import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:mime/mime.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// What came of giving a file to the system.
enum HandOver { done, notAllowed, failed }

/// Puts the picture or video in [media] into the photos of the device.
Future<HandOver> saveToPhotos(GatedFile media, String name) async {
  try {
    if (!await Gal.requestPermission()) return HandOver.notAllowed;
    await _withNamedCopy(
      media,
      name,
      media.format.kind == MediaKind.video ? Gal.putVideo : Gal.putImage,
    );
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

/// Whether [saveToDownloads] works here, once [findDownloads] is done. Android
/// offers it from version 10 on, and the share sheet of iOS saves files.
bool get hasDownloads => _hasDownloads;
bool _hasDownloads = false;

Future<void> findDownloads() async =>
    _hasDownloads = await _downloads.invokeMethod<bool>('isOffered') ?? false;

/// Puts [media] into the downloads of the device.
Future<HandOver> saveToDownloads(GatedFile media, String name) =>
    _saveToDownloads(
      media.file,
      safeFileName(name, media.format),
      _mimeTypeOf(media, name),
    );

Future<HandOver> _saveToDownloads(
  File file,
  String name,
  String mimeType,
) async {
  try {
    final isSaved = await _downloads.invokeMethod<bool>('save', {
      'path': file.path,
      'name': name,
      'mimeType': mimeType,
    });
    return isSaved! ? HandOver.done : HandOver.failed;
  } on PlatformException {
    return HandOver.failed;
  }
}

const _downloads = OptionalMethodChannel('world.obby.mobile/downloads');

/// A file that we do not know is what its name says.
String _mimeTypeOf(GatedFile media, String name) => switch (media.format) {
  MediaFormat.other => lookupMimeType(name) ?? media.format.mimeType,
  final format => format.mimeType,
};

/// Lets the reader pick an app for [media]. A tablet points at [from].
Future<HandOver> shareFile(
  GatedFile media,
  String name, {
  required Rect from,
}) async {
  try {
    await _withNamedCopy(
      media,
      name,
      (path) => SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: _mimeTypeOf(media, name))],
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

/// Puts [file], which waits to be sent under its own name, where the reader
/// can find it later. A tablet points at [from].
Future<HandOver> keepFile(File file, {required Rect from}) async {
  if (hasDownloads) {
    return await _saveToDownloads(
      file,
      p.basename(file.path),
      lookupMimeType(file.path) ?? 'application/octet-stream',
    );
  }
  try {
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], sharePositionOrigin: from),
    );
    return HandOver.done;
  } on PlatformException {
    return HandOver.failed;
  }
}

/// Deletes the copies that stayed behind because the system ended the app, or
/// because the app we shared with was still reading.
Future<void> deleteHandedOver() async {
  await deleteCopies(Directory.systemTemp);
  if (Platform.isAndroid) await deleteCopies(await getTemporaryDirectory());
}

@visibleForTesting
Future<void> deleteCopies(Directory folder) => _delete([
  for (final entry in folder.listSync())
    if (entry is Directory &&
        (p.basename(entry.path).startsWith(copyFolder) ||
            p.basename(entry.path) == 'share_plus'))
      entry,
]);

Future<void> _delete(Iterable<FileSystemEntity> entries) async {
  for (final entry in entries) {
    try {
      await entry.delete(recursive: true);
    } on FileSystemException {
      // The system clears these folders too, so it may be gone already.
      continue;
    }
  }
}

/// Deletes what the pickers copied for us when the app ended before we took it.
/// It can still tell where a photo was taken.
Future<void> deletePickerCopies() async {
  if (Platform.isIOS) await deletePickerCopiesIn(Directory.systemTemp);
  if (Platform.isAndroid) {
    await deletePickerCopiesIn(await getTemporaryDirectory());
  }
}

@visibleForTesting
Future<void> deletePickerCopiesIn(Directory folder) => _delete([
  for (final entry in folder.listSync())
    if (_pickerCopy.hasMatch(p.basename(entry.path))) entry,
]);

/// The pickers name some of theirs only by a random id.
final _pickerCopy = RegExp(
  r'^((flutter_)?file_picker$|image_picker|[0-9a-f]{8}(-[0-9a-f]{4}){3}-)',
  caseSensitive: false,
);

/// How the folders start that we delete when the app starts.
const copyFolder = 'hand_over';

/// Apps show the name of the file they get, and ours are named by a hash.
Future<void> _withNamedCopy(
  GatedFile media,
  String name,
  Future<void> Function(String path) use,
) async {
  final folder = await Directory.systemTemp.createTemp(copyFolder);
  try {
    final copy = await media.file.copy(
      '${folder.path}/${safeFileName(name, media.format)}',
    );
    await use(copy.path);
  } finally {
    await folder.delete(recursive: true);
  }
}
