import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/system_log.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/features/media/viewer/copy_picture.dart';

Future<void> main(List<String> arguments) async {
  installNetworkGuard();
  if (Platform.isAndroid && !kDebugMode) logOnlyErrors();
  WidgetsFlutterBinding.ensureInitialized();
  final isPhone = Platform.isAndroid || Platform.isIOS;
  final folders = await AppFolders.find();
  // The reader can open the app while the system starts it without a window,
  // and nobody tells us again.
  final hasWindow =
      !arguments.contains('no-window') ||
      switch (WidgetsBinding.instance.lifecycleState) {
        .resumed || .inactive => true,
        .hidden || .paused || .detached || null => false,
      };
  runApp(
    ObbyApp(
      folders,
      hasWindow: hasWindow,
      networkChanges: Connectivity().onConnectivityChanged,
      links: isPhone
          ? const EventChannel('world.obby.mobile/links')
                .receiveBroadcastStream()
                .cast()
          : const Stream.empty(),
      shared: isPhone ? sharedWithUs : const Stream.empty(),
      pressedChats: isPhone ? pressedChats : const Stream.empty(),
    ),
  );
  unawaited(findDownloads());
  unawaited(deleteHandedOver());
  watchCopiedPicture(hasWindow: hasWindow);
}
