import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// Folders of a phone that had the app before.
AppFolders newFolders() {
  final folder = Directory.systemTemp.createTempSync('app');
  addTearDown(() => folder.deleteSync(recursive: true));
  return AppFolders(
    settings: folder,
    noBackup: Directory('${folder.path}/no_backup'),
  );
}

void saveServer(
  ValueStore values,
  String server, {
  String name = '',
  int port = 6697,
  List<String> channels = const [],
}) {
  void set<T extends Object>(Setting<T> setting, T value) =>
      values.of(setting, server: server).value = value;
  set(Setting.serverName, name);
  set(Setting.host, 'localhost');
  set(Setting.port, port);
  set(Setting.isSecure, false);
  set(Setting.nick, 'maya');
  set(Setting.joinedChannels, channels);
  values.of(Setting.servers).value = [
    ...values.of(Setting.servers).value,
    server,
  ];
}

/// Writes what [change] sets to the disk, as an earlier run of the app did.
Future<void> saveValues(
  AppFolders folders,
  void Function(ValueStore values) change,
) async {
  final values = ValueStore.open(folders.values);
  change(values);
  await values.file.save();
}
