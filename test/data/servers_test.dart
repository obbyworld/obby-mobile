import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' show CaseFolded, CommandSend;
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

import 'db/history_fixture.dart';

class _KeyStore extends TestFlutterSecureStoragePlatform {
  new() : super({});

  bool refuses = false;

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    if (refuses) throw PlatformException(code: 'refused');
    return await super.delete(key: key, options: options);
  }
}

void main() {
  late Directory folder;
  late _KeyStore keyStore;
  late HistoryStore disk;
  late HistoryStore memory;
  late ValueStore values;
  late Drafts drafts;
  late SecretStore secrets;

  Future<void> addServer(String id, {String account = ''}) async {
    values.of(Setting.servers).value = [
      ...values.of(Setting.servers).value,
      id,
    ];
    values.of(Setting.host, server: id).value = 'IRC.example.org';
    values.of(Setting.account, server: id).value = account;
    final picked = File('${folder.path}/$id.png')..writeAsStringSync(id);
    final copy = await drafts.attach(picked, isKept: true);
    drafts.write(
      id,
      '#general',
      Draft(text: 'draft on $id', attachments: [copy]),
      isKept: true,
    );
    await secrets.save(
      secretOf(values, id, .accountPassword),
      const Secret('hunter2'),
    );
    final chat = (network: networkOf(values, id), target: '#general');
    for (final store in [disk, memory]) {
      await store.save([said('hello from $id', at: 10)], chat: chat);
    }
  }

  Future<List<String>> textsOf(HistoryStore store, String id) =>
      store.texts((network: networkOf(values, id), target: '#general'));

  int copies() => Directory('${folder.path}/attachments').listSync().length;

  Future<void> forget(String id) => forgetServer(
    id,
    histories: [disk, memory],
    drafts: drafts,
    secrets: secrets,
    values: values,
    gate: Gate(cacheDirectory: Directory('${folder.path}/media')),
  );

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('servers');
    addTearDown(() => folder.deleteSync(recursive: true));
    FlutterSecureStoragePlatform.instance = keyStore = _KeyStore();
    disk = await openHistory();
    memory = await HistoryStore.openInMemory();
    addTearDown(memory.closeForAll);
    values = ValueStore.open(File('${folder.path}/values.json'));
    drafts = Drafts.open(values, Directory('${folder.path}/attachments'));
    secrets = await SecretStore.open(
      File('${folder.path}/names.json'),
      isFreshInstall: true,
    );
  });

  test('a deleted server takes all it had with it and no more', () async {
    await addServer('home', account: 'ada');
    await addServer('work', account: 'eve');
    final gone = (network: networkOf(values, 'home'), target: '#general');
    await forget('home');
    for (final store in [disk, memory]) {
      expect(await store.texts(gone), isEmpty);
      expect(await textsOf(store, 'work'), ['hello from work']);
    }
    expect(copies(), 1);
    expect(keyStore.data.keys, [
      '["work","accountPassword","irc.example.org:6697"]',
    ]);
    expect(values.servers, ['work']);
    expect(values.of(Setting.servers).value, ['work']);
    expect(drafts.read('work', '#general').text, 'draft on work');
  });

  test('a deletion that failed can be repeated', () async {
    await addServer('home');
    keyStore.refuses = true;
    await expectLater(forget('home'), throwsA(isA<SecretException>()));
    expect(values.of(Setting.servers).value, ['home']);
    keyStore.refuses = false;
    await forget('home');
    expect(keyStore.data, isEmpty);
    expect(copies(), 0);
    expect(values.servers, isEmpty);
  });

  test('a history that another server shares stays', () async {
    await addServer('home', account: 'ada');
    await addServer('again', account: 'ada');
    expect(networkOf(values, 'again'), network);
    await forget('home');
    expect(await textsOf(disk, 'again'), [
      'hello from home',
      'hello from again',
    ]);
    await forget('again');
    expect(await disk.texts(), isEmpty);
  });

  test('a closed chat is forgotten once nothing of it is saved', () async {
    await addServer('home', account: 'ada');
    final chat = (network: networkOf(values, 'home'), target: 'bob');
    ValueNotifier<T> of<T extends Object>(Setting<T> setting) =>
        values.of(setting, server: 'home');
    Future<bool> forgetBob() =>
        forgetChat('home', chat, disk: disk, drafts: drafts, values: values);
    final closedAt = values.of(Setting.closedAtMs, server: 'home', chat: 'bob')
      ..value = 7;
    final picked = File('${folder.path}/cat.png')..writeAsStringSync('cat');
    drafts.write(
      'home',
      'bob',
      Draft(
        text: 'psst',
        attachments: [await drafts.attach(picked, isKept: true)],
      ),
      isKept: true,
    );
    of(Setting.pinnedChats).value = ['bob', '#tea'];
    of(Setting.channelTree).value = [
      {
        'id': 'x',
        'items': ['#tea', 'bob'],
      },
      'bob',
    ];
    await disk.save([said('hello', at: 5)], chat: chat);
    expect(await forgetBob(), isFalse);
    expect(values.chatsOf('home'), contains('bob'));

    await disk.write.clearEverything();
    await disk.write.addSend(
      chat,
      timeMs: 6,
      command: const CommandSend(id: 1, target: 'bob', text: 'not sent yet'),
    );
    expect(await forgetBob(), isFalse);
    await disk.write.removeSend(1);

    await addServer('again', account: 'ada');
    expect(await forgetBob(), isFalse);
    values.of(Setting.account, server: 'again').value = 'eve';

    expect(await forgetBob(), isTrue);
    expect(await disk.read.about(chat), isNull);
    expect(values.chatsOf('home'), ['#general']);
    expect(drafts.read('home', 'bob').isEmpty, isTrue);
    expect(copies(), 2);
    expect(of(Setting.pinnedChats).value, ['#tea']);
    expect(of(Setting.channelTree).value, [
      {
        'id': 'x',
        'items': ['#tea'],
      },
    ]);
    expect(closedAt.value, 7);
  });

  test('a new name moves along in every list, and only there', () {
    CaseFolded fold(String name) => name.toLowerCase();
    ValueNotifier<T> of<T extends Object>(Setting<T> setting) =>
        values.of(setting, server: 'home');
    of(Setting.joinedChannels).value = ['#Tea', '#coffee'];
    of(Setting.pinnedChats).value = ['#tea', 'bob'];
    of(Setting.channelTree).value = [
      '#coffee',
      {
        'id': 'x',
        'items': ['#tea', 'bob'],
      },
    ];
    var changes = 0;
    for (final setting in [Setting.pinnedChats, Setting.channelTree]) {
      of<Object>(setting).addListener(() => changes++);
    }
    renameChat(values, drafts, 'home', 'carol', 'dave', fold: fold);
    expect(changes, 0);

    renameChat(values, drafts, 'home', 'bob', 'robert', fold: fold);
    renameChannel(values, drafts, 'home', '#TEA', '#Cocoa', fold: fold);
    expect(of(Setting.joinedChannels).value, ['#Cocoa', '#coffee']);
    expect(of(Setting.pinnedChats).value, ['#cocoa', 'robert']);
    expect(of(Setting.channelTree).value, [
      '#coffee',
      {
        'id': 'x',
        'items': ['#cocoa', 'robert'],
      },
    ]);
  });
}
