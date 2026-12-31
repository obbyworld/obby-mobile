import 'dart:io';

import 'package:flutter/services.dart';
import 'package:obby_mobile/data/media/hand_over.dart';

/// A file that the reader chose, which is ours to move and to delete. Without a
/// name it goes by the one it has on the disk.
typedef ReceivedFile = ({File file, String? name});

void deleteReceived(List<ReceivedFile> picked) {
  for (final (:file, name: _) in picked) {
    // The system clears the folder it is in too.
    if (file.existsSync()) file.deleteSync();
  }
}

/// What another app shares with us. It is not complete when a file was too
/// large, or when we could not read one.
typedef Shared = ({List<ReceivedFile> files, String text, bool isComplete});

/// More would only slow the field down.
const _longestText = 20000;

/// One waits in the system's part of the app until somebody listens.
Stream<Shared> get sharedWithUs =>
    const EventChannel('world.obby.mobile/shared')
        .receiveBroadcastStream()
        .map((event) => readShared(event as Map<Object?, Object?>));

Shared readShared(Map<Object?, Object?> event) => (
  files: [
    for (final file in (event['files']! as List).cast<Map<Object?, Object?>>())
      (file: File(file['path']! as String), name: file['name'] as String?),
  ],
  text: String.fromCharCodes(
    (event['text'] as String? ?? '').runes.take(_longestText),
  ),
  isComplete: event['isComplete']! as bool,
);

const _copied = OptionalMethodChannel('world.obby.mobile/copied');

/// Whether a picture is on the clipboard. The systems let us ask that without
/// telling the reader that we look.
Future<bool> hasCopiedPicture() async =>
    await _copied.invokeMethod<bool>('hasPicture') ?? false;

/// A copy of the picture on the clipboard. Call it only when the reader pastes.
Future<File?> takeCopiedPicture() async =>
    switch (await _copied.invokeMethod<String>('takePicture')) {
      final path? => File(path),
      null => null,
    };

/// Saves a picture that a keyboard gave us.
Future<File> savePicture(Uint8List picture) async {
  final folder = await Directory.systemTemp.createTemp(copyFolder);
  return await File('${folder.path}/picture').writeAsBytes(picture);
}
