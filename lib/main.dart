import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';

Future<void> main() async {
  installNetworkGuard();
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ObbyApp(
      await AppFolders.find(),
      networkChanges: Connectivity().onConnectivityChanged,
    ),
  );
}
