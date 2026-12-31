import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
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

/// Why we do not have all the files that another app shared.
enum MissingFiles { tooMuch, unreadable }

typedef SharedFiles = ({List<ReceivedFile> files, MissingFiles? missing});

/// What another app shares with us. That app decides how long it takes until we
/// have copies of its files.
typedef Shared = ({String text, Future<SharedFiles> files});

Future<void> deleteShared(Shared shared) async =>
    deleteReceived((await shared.files).files);

/// More would only slow the field down.
const _longestText = 20000;

/// One waits in the system's part of the app until somebody listens.
Stream<Shared> get sharedWithUs => readShared(
  const EventChannel('world.obby.mobile/shared').receiveBroadcastStream(),
);

/// Files that take a while come in a second event with the same id. Another app
/// can also share nothing at all, which we leave out.
Stream<Shared> readShared(Stream<Object?> events) {
  final copying = <Object?, Completer<SharedFiles>>{};
  return events.cast<Map<Object?, Object?>>().expand((event) {
    if (!event.containsKey('text')) {
      copying.remove(event['id'])?.complete(_filesOf(event));
      return const [];
    }
    final text = String.fromCharCodes(
      (event['text'] as String? ?? '').runes.take(_longestText),
    );
    if (!event.containsKey('files')) {
      final files = copying[event['id']] = Completer();
      return [(text: text, files: files.future)];
    }
    final shared = _filesOf(event);
    return [
      if (text.trim().isNotEmpty ||
          shared.files.isNotEmpty ||
          shared.missing != null)
        (text: text, files: SynchronousFuture(shared)),
    ];
  });
}

SharedFiles _filesOf(Map<Object?, Object?> event) => (
  files: [
    for (final file in (event['files']! as List).cast<Map<Object?, Object?>>())
      (file: File(file['path']! as String), name: file['name'] as String?),
  ],
  missing: switch (event['missing']) {
    final String missing => MissingFiles.values.byName(missing),
    _ => null,
  },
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
