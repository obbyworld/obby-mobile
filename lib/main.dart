import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:provider/provider.dart';

Future<void> main() async {
  installNetworkGuard();
  WidgetsFlutterBinding.ensureInitialized();
  final folders = await AppFolders.find();
  final isFreshInstall = folders.isFreshInstall;
  final values = ValueStore.open(folders.values);
  final (secrets, disk, memory) = await (
    SecretStore.open(folders.secretNames, isFreshInstall: isFreshInstall),
    HistoryStore.open(folders.history),
    HistoryStore.openInMemory(),
  ).wait;
  final drafts = Drafts.open(values, folders.attachments);
  final connections = await Connections.start(
    values: values,
    secrets: secrets,
    drafts: drafts,
    disk: disk,
    memory: memory,
    networkChanges: Connectivity().onConnectivityChanged,
  );
  runApp(
    MultiProvider(
      providers: [
        Provider.value(value: values),
        Provider.value(value: secrets),
        Provider.value(value: drafts),
        Provider.value(value: connections),
      ],
      child: const ObbyApp(),
    ),
  );
}
