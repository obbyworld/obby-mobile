import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';

/// A key store that can refuse, and that remembers the options of each call.
class _KeyStore extends TestFlutterSecureStoragePlatform {
  new() : super({});

  PlatformException? refusal;
  final List<Map<String, String>> options = [];

  void _use(Map<String, String> options) {
    this.options.add(options);
    if (refusal case final refusal?) throw refusal;
  }

  /// Holds what is written back until it completes.
  Completer<void>? holding;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    _use(options);
    return await super.read(key: key, options: options);
  }

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    _use(options);
    await holding?.future;
    return await super.write(key: key, value: value, options: options);
  }

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    _use(options);
    return await super.delete(key: key, options: options);
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async {
    _use(options);
    return await super.readAll(options: options);
  }

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    if (options['resetOnError'] == 'true') refusal = null;
    _use(options);
    return await super.deleteAll(options: options);
  }
}

void main() {
  late Directory folder;
  late _KeyStore keyStore;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('secrets');
    addTearDown(() => folder.deleteSync(recursive: true));
    FlutterSecureStoragePlatform.instance = keyStore = _KeyStore();
  });

  final broken = PlatformException(code: 'Exception encountered');
  final locked = PlatformException(
    code: 'Unexpected security result code',
    details: -25308,
  );
  const password = SecretId('home', SecretKind.accountPassword);
  const identity = SecretId('home', SecretKind.encryptionKeys);
  const channelKey = SecretId('home', SecretKind.channelKey, chat: '#staff');
  const other = SecretId('home2', SecretKind.accountPassword);

  Future<SecretStore> open({bool isFreshInstall = false}) => SecretStore.open(
    File('${folder.path}/names.json'),
    isFreshInstall: isFreshInstall,
  );

  Matcher found(String value) =>
      isA<Secret>().having((secret) => secret.reveal(), 'text', value);

  Matcher fails(SecretProblem problem) => throwsA(
    isA<SecretException>().having((error) => error.problem, 'why', problem),
  );

  test('a secret shows nothing when printed and has no JSON', () {
    const secret = Secret('hunter2');
    expect('$secret', isNot(contains('hunter2')));
    expect(
      () => jsonEncode({'password': secret}),
      throwsA(
        isA<JsonUnsupportedObjectError>().having(
          (error) => '$error',
          'text',
          isNot(contains('hunter2')),
        ),
      ),
    );
  });

  test(
    'secrets survive a restart and only their names are in a file',
    () async {
      final store = await open(isFreshInstall: true);
      expect(await store.read(password), isNull);
      await store.save(password, const Secret('hunter2'));
      await store.save(channelKey, const Secret('letmein'));

      final after = await open();
      expect(await after.read(password), found('hunter2'));
      expect(await after.read(channelKey), found('letmein'));
      expect(await after.read(identity), isNull);
      final files = folder.listSync(recursive: true).whereType<File>();
      expect(files, isNotEmpty);
      for (final file in files) {
        expect(
          file.readAsStringSync(),
          isNot(anyOf(contains('hunter2'), contains('letmein'))),
        );
      }
    },
  );

  test('a lost secret is reported and replaced only when asked', () async {
    await (await open()).save(identity, const Secret('old'));
    keyStore.data.clear();
    final store = await open();
    await expectLater(store.read(identity), fails(.lost));
    await expectLater(store.save(identity, const Secret('new')), fails(.lost));
    expect(keyStore.data, isEmpty);
    await store.save(identity, const Secret('new'), replaceLost: true);
    expect(await store.read(identity), found('new'));
  });

  for (final (name, refusal) in [('broken', broken), ('locked', locked)]) {
    test(
      'a $name key store is not a loss, even when asked to replace',
      () async {
        final store = await open();
        await store.save(identity, const Secret('old'));
        keyStore.refusal = refusal;
        await expectLater(store.read(identity), fails(.unavailable));
        await expectLater((await open()).read(identity), fails(.unavailable));
        expect(await store.read(password), isNull);
        await expectLater(
          store.save(identity, const Secret('new'), replaceLost: true),
          fails(.unavailable),
        );
        await expectLater(store.delete(identity), fails(.unavailable));
        keyStore.refusal = null;
        expect(await store.read(identity), found('old'));
      },
    );
  }

  test('what one address has goes to another only when it is moved', () async {
    SecretId at(String address, {String server = 'home', String? chat}) =>
        SecretId(server, .channelKey, address: address, chat: chat);
    final store = await open();
    await store.save(at('a:1', chat: '#staff'), const Secret('letmein'));
    await store.save(at('a:1', chat: '#lost'), const Secret('gone'));
    await store.save(at('a:1', server: 'work'), const Secret('other'));
    await store.save(identity, const Secret('me'));
    keyStore.data.removeWhere((name, _) => name.contains('#lost'));
    expect(await store.read(at('b:2', chat: '#staff')), isNull);
    expect(await store.hasAny('home', address: 'b:2'), isFalse);

    await store.move('home', from: 'a:1', to: 'b:2');
    expect(await store.read(at('b:2', chat: '#staff')), found('letmein'));
    expect(await store.read(at('a:1', chat: '#staff')), isNull);
    expect(await store.read(at('a:1', server: 'work')), found('other'));
    expect(await store.read(identity), found('me'));
    expect(await store.hasAny('home', address: 'b:2'), isTrue);
  });

  test('a secret is not lost before the key store has it', () async {
    final store = await open();
    final holding = keyStore.holding = Completer();
    final saving = store.save(identity, const Secret('new'));
    final names = File('${folder.path}/names.json');
    while (!names.existsSync()) {
      await pumpEventQueue();
    }
    expect(await store.read(identity), isNull);
    // The app ended right then, and the reader enters it again.
    final after = await open();
    expect(await after.read(identity), isNull);
    holding.complete();
    await saving;
    await after.save(identity, const Secret('newer'));
    expect(await (await open()).read(identity), found('newer'));
    keyStore.data.clear();
    await expectLater((await open()).read(identity), fails(.lost));
  });

  test('two secrets saved at once are both kept', () async {
    final store = await open();
    await [
      store.save(password, const Secret('hunter2')),
      store.save(channelKey, const Secret('letmein')),
    ].wait;
    expect(await store.read(password), found('hunter2'));
    expect(await store.read(channelKey), found('letmein'));
  });

  test('a failed first save leaves no loss behind', () async {
    final store = await open();
    Directory('${folder.path}/names.json.new').createSync();
    await expectLater(
      store.save(password, const Secret('hunter2')),
      fails(.unavailable),
    );
    expect(keyStore.data, isEmpty);
    expect(await store.read(password), isNull);
    Directory('${folder.path}/names.json.new').deleteSync();
    await store.save(password, const Secret('hunter2'));
    expect(await (await open()).read(password), found('hunter2'));
  });

  test(
    'starting over gets past a broken key and tells what was lost',
    () async {
      final store = await open();
      await store.save(password, const Secret('hunter2'));
      keyStore.refusal = broken;
      await store.startOver();
      await expectLater(store.read(password), fails(.lost));
      await store.save(password, const Secret('again'), replaceLost: true);
      expect(await store.read(password), found('again'));
    },
  );

  test('a fresh install never sees what an earlier one left', () async {
    keyStore.data['["home","accountPassword"]'] = 'secret';
    final store = await open(isFreshInstall: true);
    expect(await store.read(password), isNull);
    expect(keyStore.data, isEmpty);
  });

  test(
    'the secrets of an earlier install go once the key store lets us',
    () async {
      keyStore.data['["home","accountPassword"]'] = 'secret';
      keyStore.refusal = locked;
      final store = await open(isFreshInstall: true);
      await expectLater(store.read(password), fails(.unavailable));

      final after = await open();
      keyStore.refusal = null;
      expect(await Future.wait([after.read(password), after.read(other)]), [
        isNull,
        isNull,
      ]);
      expect(keyStore.data, isEmpty);
      await after.save(password, const Secret('hunter2'));
      expect(await (await open()).read(password), found('hunter2'));
    },
  );

  test('a damaged list of names never deletes a secret', () async {
    await (await open()).save(password, const Secret('hunter2'));
    File('${folder.path}/names.json').writeAsStringSync('{');
    expect(
      await (await open(isFreshInstall: true)).read(password),
      found('hunter2'),
    );
    keyStore.data.clear();
    await expectLater((await open()).read(password), fails(.lost));
  });

  test('forgetting a server deletes all its secrets and no others', () async {
    final store = await open();
    for (final id in [password, identity, channelKey, other]) {
      await store.save(id, const Secret('hunter2'));
    }
    await store.forgetServer('home');
    expect(keyStore.data, hasLength(1));
    final after = await open();
    expect(await after.read(password), isNull);
    expect(await after.read(other), found('hunter2'));
    await after.delete(other);
    expect(keyStore.data, isEmpty);
  });

  test('secrets stay on this phone, on both systems', () async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await (await open()).save(password, const Secret('hunter2'));
    expect(
      keyStore.options.map((options) => options['resetOnError']),
      everyElement('false'),
    );
    keyStore.options.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await (await open()).save(password, const Secret('hunter2'));
    for (final options in keyStore.options) {
      expect(options['accessibility'], 'first_unlock_this_device');
      expect(options['synchronizable'], 'false');
    }
    expect(keyStore.options, isNotEmpty);
  });
}
