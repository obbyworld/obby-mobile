import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/media/received_files.dart';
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

/// Whether [deleteCopiedPicture] has something to do since the app started.
bool get hasCopyOnDisk => _hasCopyOnDisk;
bool _hasCopyOnDisk = false;

/// Deletes the file of [copyPicture], unless the clipboard still needs it.
Future<void> deleteCopiedPicture() async {
  if (_staysOnDisk) {
    await _untilInFront();
    if (await hasCopiedPicture()) return;
  }
  final file = await _copyOnDisk();
  if (file.existsSync()) file.deleteSync();
  _hasCopyOnDisk = false;
}

/// Android tells only the app in front what is on the clipboard.
Future<void> _untilInFront() async {
  if (WidgetsBinding.instance.lifecycleState == .resumed) return;
  final isInFront = Completer<void>();
  final lifecycle = AppLifecycleListener(
    onResume: () {
      if (!isInFront.isCompleted) isInFront.complete();
    },
  );
  await isInFront.future;
  lifecycle.dispose();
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
    _staysOnDisk ? _hasCopyOnDisk = true : await file.delete();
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
