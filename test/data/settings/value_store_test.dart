import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/gate.dart' show MediaLevel;
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

void main() {
  late File file;

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('settings');
    addTearDown(() => folder.deleteSync(recursive: true));
    file = File('${folder.path}/settings.json');
  });

  ValueStore reopened() => ValueStore.open(file);

  test('a change is told to every listener and survives a restart', () async {
    final store = reopened();
    final seen = <bool>[];
    final motd = store.of(Setting.showMotd);
    motd.addListener(() => seen.add(motd.value));
    store.of(Setting.showMotd).value = false;
    store.of(Setting.mediaLevel).value = MediaLevel.off;
    store.of(Setting.ignoreList).value = ['a!*@*'];
    store.of(Setting.scrollPosition, server: 'home', chat: '#general').value =
        const ScrollPosition((timeMs: 10, id: 7), 0.5);
    await store.file.save();
    expect(seen, [false]);

    final after = reopened();
    expect(after.of(Setting.showMotd).value, isFalse);
    expect(after.of(Setting.mediaLevel).value, MediaLevel.off);
    expect(after.of(Setting.ignoreList).value, ['a!*@*']);
    final position = after
        .of(Setting.scrollPosition, server: 'home', chat: '#general')
        .value;
    expect(position.place, (timeMs: 10, id: 7));
    expect(position.alignment, 0.5);
  });

  test('a value keeps its own type when it is first read as another', () {
    final store = reopened();
    const all = <Setting<Object>>[Setting.showMotd, Setting.ignoreList];
    all.forEach(store.of);
    expect(store.of(Setting.showMotd).value, isTrue);
    store.of(Setting.ignoreList).value = ['a!*@*'];
    expect(store.of(Setting.ignoreList).value, ['a!*@*']);
  });

  test('servers and chats keep their own values', () {
    final store = reopened();
    store.of(Setting.nick, server: 'home').value = 'ada';
    expect(store.of(Setting.nick, server: 'work').value, '');
    expect(() => store.of(Setting.nick), throwsArgumentError);
    expect(
      () => store.of(Setting.showMotd, server: 'home'),
      throwsArgumentError,
    );
  });

  test('forgetting a server leaves nothing of it', () async {
    final store = reopened();
    final nick = store.of(Setting.nick, server: 'home')..value = 'ada';
    store.of(Setting.muted, server: 'home', chat: '#general').value = true;
    store.of(Setting.nick, server: 'work').value = 'ada at work';
    store.of(Setting.servers).value = ['home', 'work'];
    store.of(Setting.openServer).value = 'home';
    File('${file.path}.damaged').writeAsStringSync('home');
    await store.forgetServer('home');
    expect(nick.value, '');
    expect(
      store.of(Setting.muted, server: 'home', chat: '#general').value,
      isFalse,
    );
    expect(file.readAsStringSync(), isNot(contains('home')));
    expect(File('${file.path}.damaged').existsSync(), isFalse);
    expect(reopened().of(Setting.servers).value, ['work']);
    expect(reopened().of(Setting.nick, server: 'work').value, 'ada at work');
  });

  test('a value from a newer app reads as the initial one and stays', () async {
    file.writeAsStringSync(
      '{"app":{"mediaLevel":"everything","historyLimitMb":7,"newSetting":1},'
      '"servers":{"home":{"values":{"port":"x","newer":[1]},"chats":3}}}',
    );
    final store = reopened();
    expect(store.of(Setting.mediaLevel).value, MediaLevel.safe);
    expect(store.of(Setting.historyLimitMb).value, 500);
    expect(store.of(Setting.port, server: 'home').value, 6697);
    expect(
      store.of(Setting.muted, server: 'home', chat: '#general').value,
      isFalse,
    );
    store.of(Setting.nick, server: 'home').value = 'ada';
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
    }
    file.writeAsBytesSync([0xff, 0xfe, 0x00]);
    expect(reopened().file.damaged!.lengthSync(), 3);
    expect(file.parent.listSync(), hasLength(1));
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

  test('a change made while a write fails gets a try of its own', () async {
    for (var turns = 0; turns < 40; turns++) {
      final store = reopened();
      final obstacle = Directory('${file.path}.new')..createSync();
      final failing = store.file.save();
      for (var turn = 0; turn < turns; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      obstacle.deleteSync();
      store.of(Setting.nick, server: 'home').value = 'ada$turns';
      await store.file.save();
      await failing;
      expect(store.file.failure.value, isNull, reason: 'after $turns turns');
      expect(reopened().of(Setting.nick, server: 'home').value, 'ada$turns');
    }
  });

  test('changes made while a write is running are not lost', () async {
    final store = reopened();
    final name = store.of(Setting.nick, server: 'home');
    for (var i = 0; i < 100; i++) {
      name.value = 'ada$i';
      if (i % 10 == 0) await Future<void>.delayed(Duration.zero);
    }
    await store.file.save();
    expect(reopened().of(Setting.nick, server: 'home').value, 'ada99');
  });

  test('a value that cannot be written is refused alone', () async {
    final store = reopened();
    final position = store.of(
      Setting.scrollPosition,
      server: 'home',
      chat: '#general',
    );
    for (final alignment in [double.nan, double.infinity]) {
      expect(
        () => position.value = ScrollPosition(null, alignment),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
    }
    expect(position.value, ScrollPosition.newest);
    store.of(Setting.showMotd).value = false;
    await store.file.save();
    expect(reopened().of(Setting.showMotd).value, isFalse);
  });

  group('a renamed channel', () {
    test('keeps its values', () async {
      final store = reopened();
      ValueNotifier<bool> muted(String chat) =>
          store.of(Setting.muted, server: 'home', chat: chat);
      final before = muted('#general')..value = true;
      final after = muted('#lounge');
      store.renameChat('home', '#general', '#lounge');
      expect((before.value, after.value), (false, true));
      await store.file.save();
      expect(reopened().chatsOf('home'), ['#lounge']);
    });

    test('leaves the values of a chat that has the new name alone', () {
      final store = reopened();
      ValueNotifier<Draft> draft(String chat) =>
          store.of(Setting.draft, server: 'home', chat: chat);
      draft('#general').value = const Draft(text: 'old');
      draft('#lounge').value = const Draft(text: 'there');
      store.renameChat('home', '#general', '#lounge');
      expect(draft('#general').value.text, 'old');
      expect(draft('#lounge').value.text, 'there');
    });
  });

  test('every initial value can be saved and read again', () {
    for (final setting in Setting.values) {
      final initial = setting.initial;
      final json = jsonEncode(initial is Enum ? initial.name : initial);
      final read = setting.fromJson(jsonDecode(json)) ?? initial;
      expect(
        jsonEncode(read is Enum ? read.name : read),
        json,
        reason: setting.name,
      );
    }
  });

  test('a choice lists all it can be', () {
    for (final setting in Setting.values) {
      if (setting.initial is Enum) {
        expect(setting.options, isNotNull, reason: setting.name);
      }
      if (setting.options case final options?) {
        expect(options, contains(setting.initial), reason: setting.name);
      }
    }
  });
}
