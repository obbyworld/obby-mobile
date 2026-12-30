import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/settings/app_memory.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/stored_value.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

void main() {
  late File file;

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('settings');
    addTearDown(() => folder.deleteSync(recursive: true));
    file = File('${folder.path}/settings.json');
  });

  ValueStore reopened() => ValueStore.open(file);
  const home = Place.server('home');
  const work = Place.server('work');
  const chat = Place.chat('home', '#general');

  test('a change is told to every listener and survives a restart', () async {
    final store = reopened();
    final seen = <bool>[];
    final motd = store.of(Setting.showMotd);
    motd.addListener(() => seen.add(motd.value));
    store.of(Setting.showMotd).value = false;
    store.of(Setting.mediaLevel).value = MediaLevel.off;
    store.of(Setting.ignoreList).value = ['a!*@*'];
    store.of(AppMemory.scrollPosition, chat).value = const ScrollPosition(
      7,
      0.5,
    );
    await store.file.save();
    expect(seen, [false]);

    final after = reopened();
    expect(after.of(Setting.showMotd).value, isFalse);
    expect(after.of(Setting.mediaLevel).value, MediaLevel.off);
    expect(after.of(Setting.ignoreList).value, ['a!*@*']);
    final position = after.of(AppMemory.scrollPosition, chat).value;
    expect((position.messageId, position.alignment), (7, 0.5));
  });

  test('servers and chats keep their own values', () {
    final store = reopened();
    store.of(AppMemory.nick, home).value = 'ada';
    expect(store.of(AppMemory.nick, work).value, '');
    expect(() => store.of(AppMemory.nick), throwsArgumentError);
    expect(() => store.of(Setting.showMotd, home), throwsArgumentError);
  });

  test('forgetting a server leaves nothing of it', () async {
    final store = reopened();
    final nick = store.of(AppMemory.nick, home)..value = 'ada';
    store.of(Setting.muted, chat).value = true;
    store.of(AppMemory.nick, work).value = 'ada at work';
    store.forgetServer('home');
    expect(nick.value, '');
    expect(store.of(Setting.muted, chat).value, isFalse);
    await store.file.save();
    expect(file.readAsStringSync(), isNot(contains('home')));
    expect(reopened().of(AppMemory.nick, work).value, 'ada at work');
  });

  test('a value from a newer app reads as the initial one and stays', () async {
    file.writeAsStringSync(
      '{"app":{"mediaLevel":"everything","historyLimitMb":7,"newSetting":1},'
      '"servers":{"home":{"values":{"port":"x","newer":[1]},"chats":3}}}',
    );
    final store = reopened();
    expect(store.of(Setting.mediaLevel).value, MediaLevel.safe);
    expect(store.of(Setting.historyLimitMb).value, 500);
    expect(store.of(AppMemory.port, home).value, 6697);
    expect(store.of(Setting.muted, chat).value, isFalse);
    store.of(AppMemory.nick, home).value = 'ada';
    await store.file.save();
    final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    expect(json['app'], {
      'mediaLevel': 'everything',
      'historyLimitMb': 7,
      'newSetting': 1,
    });
    expect(json['servers'], {
      'home': {
        'values': {
          'port': 'x',
          'newer': [1],
          'nick': 'ada',
        },
        'chats': 3,
      },
    });
  });

  test('a damaged file is set aside and the app starts', () async {
    for (final content in ['{"app":{"sh', '', '[]', '\u0000\u0000']) {
      file.writeAsStringSync(content);
      final store = reopened();
      expect(store.of(Setting.showMotd).value, isTrue);
      expect(store.file.damaged!.readAsStringSync(), content);
      store.file.damaged!.deleteSync();
    }
    file.writeAsBytesSync([0xff, 0xfe, 0x00]);
    expect(reopened().file.damaged!.lengthSync(), 3);
  });

  test('a disk that refuses is reported, and the next try saves', () async {
    final store = reopened();
    final obstacle = Directory('${file.path}.new')..createSync();
    store.of(Setting.showMotd).value = false;
    await store.file.save();
    expect(store.file.failure.value, isNotNull);
    obstacle.deleteSync();
    await store.file.save();
    expect(store.file.failure.value, isNull);
    expect(reopened().of(Setting.showMotd).value, isFalse);
  });

  test('changes made while a write is running are not lost', () async {
    final store = reopened();
    final name = store.of(AppMemory.nick, home);
    for (var i = 0; i < 100; i++) {
      name.value = 'ada$i';
      if (i % 10 == 0) await Future<void>.delayed(Duration.zero);
    }
    await store.file.save();
    expect(reopened().of(AppMemory.nick, home).value, 'ada99');
  });

  test('every initial value can be saved and read again', () {
    for (final value in <StoredValue<Object>>[
      ...Setting.values,
      ...AppMemory.values,
    ]) {
      if (value == AppMemory.scrollPosition) continue;
      final json = jsonDecode(jsonEncode(value.kind.toJson(value.initial)));
      expect(value.kind.fromJson(json), value.initial, reason: value.name);
    }
  });

  test('no two values share a name', () {
    final names = [
      for (final value in [...Setting.values, ...AppMemory.values]) value.name,
    ];
    expect(names.toSet(), hasLength(names.length));
  });

  test('what a setting needs is a toggle of the same scope', () {
    for (final setting in Setting.values) {
      expect(setting.needs?.scope ?? setting.scope, setting.scope);
    }
    expect(Setting.pushMethod.onlyOn, TargetPlatform.android);
  });
}
