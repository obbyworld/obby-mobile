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
import 'package:obby_mobile/features/media/viewer/copy_picture.dart';
import 'package:obby_mobile/data/system_notifications.dart';

Future<void> main(List<String> arguments) async {
  installNetworkGuard();
  if (Platform.isAndroid && !kDebugMode) logOnlyErrors();
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ObbyApp(
      await AppFolders.find(),
      hasWindow: !arguments.contains('no-window'),
      networkChanges: Connectivity().onConnectivityChanged,
      links: Platform.isAndroid || Platform.isIOS
          ? const EventChannel('world.obby.mobile/links')
                .receiveBroadcastStream()
                .cast()
          : const Stream.empty(),
      shared: Platform.isAndroid || Platform.isIOS
          ? sharedWithUs
          : const Stream.empty(),
      pressedChats: Platform.isAndroid ? pressedChats : const Stream.empty(),
    ),
  );
  unawaited(findDownloads());
  unawaited(deleteHandedOver());
  watchCopiedPicture();
}
