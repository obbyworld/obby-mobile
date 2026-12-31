import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';

import 'saved_app.dart';

Future<void> _loadFont(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.syncValue(ByteData.sublistView(bytes)));
  await loader.load();
}

Future<void> loadFonts() async {
  await _loadFont('Recursive', 'assets/fonts/Recursive.ttf');
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  await _loadFont(
    'MaterialIcons',
    '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

Future<AppFolders> phone(
  WidgetTester tester, {
  String server = 'one',
  String chat = '',
}) async {
  final folders = newFolders();
  await tester.runAsync(
    () => saveValues(folders, (values) {
      const channels = ['#general', '#design', '#releases', '#off-topic'];
      saveServer(values, 'one', name: 'Fernwood', channels: channels);
      saveServer(values, 'two', name: 'Dunes');
      saveServer(values, 'three', name: 'Harbor');
      values.of(Setting.openServer).value = server;
      if (server.isEmpty) return;
      values.of(Setting.openChat, server: server).value = chat;
      values.of(Setting.channelTree, server: server).value = const OrderTree()
          .including(channels)
          .toJson();
    }),
  );
  return folders;
}

Future<void> compare(
  WidgetTester tester,
  AppFolders folders,
  String name, {
  Size size = const Size(360, 800),
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  Locale locale = const Locale('en'),
  GateNetwork? network,
  Stream<Shared> shared = const Stream.empty(),
  Future<void> Function()? before,
}) async {
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = size * 2;
  tester.platformDispatcher
    ..platformBrightnessTestValue = brightness
    ..textScaleFactorTestValue = textScale
    ..localesTestValue = [locale];
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    network == null
        ? offlineApp(folders, shared: shared)
        : ObbyApp(folders, gateNetwork: network),
  );
  await before?.call();
  await tester.pump(const Duration(milliseconds: 600));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );
}
