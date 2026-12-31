import 'dart:io';

import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/app/chat_notifier.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:sqlite3/sqlite3.dart';

import '../engine/engine_fixture.dart';
import 'saved_app.dart';

void main() {
  setUpAll(drawFrames);

  setUp(() {
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      {},
    );
  });

  Future<Startup> start(AppFolders folders) async {
    final startup = Startup(folders, notified: ShownNotifications());
    addTearDown(startup.close);
    await startup.run();
    return startup;
  }

  test('a history from a newer app stays as it is, and we go online', () async {
    final folders = newFolders();
    folders.noBackup.createSync();
    sqlite3.open(folders.history.path)
      ..execute('PRAGMA journal_mode = WAL')
      ..execute('PRAGMA user_version = 999')
      ..close();
    final before = folders.history.readAsBytesSync();
    final startup = await start(folders);
    expect(startup.problem, StartProblem.historyTooNew);
    expect(startup.connections, isNotNull);
    expect(folders.history.readAsBytesSync(), before);
  });

  test('a damaged history says so once', () async {
    final folders = newFolders();
    folders.noBackup.createSync();
    folders.history.writeAsStringSync('this is no database ' * 200);
    final startup = await start(folders);
    expect(startup.problem, StartProblem.historyDamaged);
    expect(startup.connections, isNotNull);
    startup.dismissProblem();
    expect(startup.problem, isNull);
    await startup.close();
    expect((await start(folders)).problem, isNull);
  });

  test('damaged settings say so, and we start without servers', () async {
    final folders = newFolders();
    folders.values.writeAsStringSync('{"app": {"serv');
    final startup = await start(folders);
    expect(startup.problem, StartProblem.settingsDamaged);
    expect(startup.values.of(Setting.servers).value, isEmpty);
  });

  test('what a chat left behind goes when the app starts', () async {
    final folders = newFolders();
    final server = Directory('${folders.noBackup.path}/media/server');
    final left = File('${server.path}/chat/secret.png')
      ..createSync(recursive: true);
    final kept = File('${server.path}/open.png')..createSync();
    await start(folders);
    await soon(() => !left.parent.existsSync());
    expect(kept.existsSync(), isTrue);
  });

  test('a history we cannot open can be tried again', () async {
    final folders = newFolders();
    final inTheWay = File(folders.noBackup.path)..writeAsStringSync('');
    final startup = await start(folders);
    expect(startup.problem, StartProblem.failed);
    expect(startup.connections, isNull);
    inTheWay.deleteSync();
    await startup.run();
    expect(startup.problem, isNull);
    expect(startup.connections, isNotNull);
  });
}
