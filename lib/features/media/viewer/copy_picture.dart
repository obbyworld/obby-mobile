import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/decoding_room.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Android's clipboard only names the file and reads it at each paste.
bool get _staysOnDisk => defaultTargetPlatform == .android;

Future<File> _copyOnDisk() async => File(
  p.join((await getTemporaryDirectory()).path, 'clipboard', 'picture.png'),
);

/// Deletes the file of [copyPicture] now and each time the reader comes back,
/// unless the clipboard still names it. Only a window can ask the clipboard.
AppLifecycleListener watchCopiedPicture({required bool hasWindow}) {
  if (hasWindow) unawaited(_deleteCopiedPicture());
  return AppLifecycleListener(onResume: _deleteCopiedPicture);
}

Future<void> _deleteCopiedPicture() async {
  if (_staysOnDisk &&
      await privacyChannel.invokeMethod<bool>('needsCopiedPicture') != false) {
    return;
  }
  final file = await _copyOnDisk();
  if (file.existsSync()) file.deleteSync();
}

/// Puts [picture] on the clipboard. The app that pastes it decodes it at full
/// size, so it gets the pixels we decoded within our own limits.
Future<HandOver> copyPicture(GatedFile picture, DecodingRoom room) async {
  try {
    final png = await _pngOf(picture, room);
    if (png == null) return HandOver.failed;
    final file = await (await _copyOnDisk()).create(recursive: true);
    await file.writeAsBytes(png.buffer.asUint8List());
    await privacyChannel.invokeMethod<void>('copyPicture', file.path);
    if (!_staysOnDisk) await file.delete();
    return HandOver.done;
    // The engine throws a plain exception for what it cannot decode.
  } on Exception {
    return HandOver.failed;
  }
}

Future<ByteData?> _pngOf(GatedFile picture, DecodingRoom room) async {
  final codec = await openPicture(
    picture,
    room: room,
    longestSide: mostSideAlone,
  );
  try {
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return png;
  } finally {
    codec.dispose();
  }
}
