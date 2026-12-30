import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/session.dart';

/// Draws frames as a phone does. `testWidgets` would stop the clock.
void drawFrames() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
}

/// All that a run of the app needs, in a folder of its own.
final class Phone {
  new _(this.folder, this.secrets, this.disk, this.memory);

  static Future<Phone> start() async {
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      {},
    );
    final folder = Directory.systemTemp.createTempSync('phone');
    final phone = Phone._(
      folder,
      await SecretStore.open(
        File('${folder.path}/secrets.json'),
        isFreshInstall: true,
      ),
      await HistoryStore.open(File('${folder.path}/history.db')),
      await HistoryStore.openInMemory(),
    );
    addTearDown(phone._stop);
    return phone;
  }

  final Directory folder;
  final SecretStore secrets;
  final HistoryStore disk;
  final HistoryStore memory;
  final StreamController<void> networkChanges = StreamController.broadcast();
  late ValueStore values = ValueStore.open(File('${folder.path}/values.json'));
  Connections? _connections;

  void addServer(
    String id, {
    required int port,
    bool isSecure = false,
    String nick = 'ada',
    List<String> channels = const [],
  }) {
    T set<T extends Object>(Setting<T> setting, T value) =>
        values.of(setting, server: id).value = value;
    set(Setting.host, 'localhost');
    set(Setting.port, port);
    set(Setting.isSecure, isSecure);
    set(Setting.nick, nick);
    set(Setting.joinedChannels, channels);
    values.of(Setting.servers).value = [
      ...values.of(Setting.servers).value,
      id,
    ];
  }

  Future<void> savePassword(String server, String password) =>
      secrets.save(SecretId(server, .accountPassword), Secret(password));

  Future<Connections> connect() async => _connections = await Connections.start(
    values: values,
    secrets: secrets,
    disk: disk,
    memory: memory,
    networkChanges: networkChanges.stream,
  );

  /// Ends the app and starts it again with what is on the disk.
  Future<Connections> restart() async {
    await _connections?.close();
    await values.file.save();
    values = ValueStore.open(File('${folder.path}/values.json'));
    return await connect();
  }

  Future<void> _stop() async {
    await _connections?.close();
    await disk.closeForAll();
    await memory.closeForAll();
    await values.file.save();
    folder.deleteSync(recursive: true);
  }
}

extension SessionHelpers on Session {
  Future<void> untilRegistered() =>
      state.until((state) => state.phase == ConnectionPhase.registered);

  Future<List<String>> texts(String chat) async => [
    for (final row in (await historyOf(chat).read.window(keyOf(chat))).messages)
      row.message.text,
  ];

  /// Waits until the saved history of a chat is right.
  Future<void> untilSaved(
    String chat,
    bool Function(List<String> texts) isRight,
  ) => _soon(() async => isRight(await texts(chat)));
}

extension Until<T> on ValueListenable<T> {
  Future<T> until(
    bool Function(T value) isRight, {
    Duration patience = const Duration(seconds: 10),
  }) async {
    await _soon(() async => isRight(value), patience);
    return value;
  }
}

Future<void> soon(bool Function() isRight) => _soon(() async => isRight());

Future<void> _soon(
  Future<bool> Function() isRight, [
  Duration patience = const Duration(seconds: 10),
]) async {
  final start = StackTrace.current;
  final waited = Stopwatch()..start();
  while (!await isRight()) {
    if (waited.elapsed > patience) {
      fail('never came\n$start');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
