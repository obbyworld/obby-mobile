import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../../data/net/sample_files.dart';
import 'media_rig.dart';

void main() {
  late MediaRig rig;
  var changes = 0;
  setUp(() async {
    rig = await MediaRig.open();
    changes = 0;
    rig.media.addListener(() => changes++);
  });
  tearDown(() async {
    rig.gate.close();
    await rig.close();
  });

  Future<void> until(bool Function() isRight) async {
    for (var i = 0; !isRight() && i < 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(isRight(), isTrue);
  }

  Future<void> loaded(String chat, String name) =>
      until(() => rig.media.emojiAt(chat, name) != null);

  test('the emoji of a chat win over the ones of the network', () async {
    rig
      ..serve(
        '/net.json',
        '{"emoji": {"a": {"url": "n/a.png"}, "b": {"url": "n/b.png"}}}'
            .codeUnits,
      )
      ..serve('/chat.json', '{"emoji": {"a": {"url": "c/a.png"}}}'.codeUnits)
      ..serve('/n/a.png', onePixelPng)
      ..serve('/c/a.png', onePixelPng);
    rig.media.usePacks(
      network: '$files/net.json',
      chats: {'#cats': '$files/chat.json'},
    );
    // The one of the network counts until the list of the chat is here.
    await until(
      () => rig.media.emojiAt('#cats', 'a') != rig.media.emojiAt('#dogs', 'a'),
    );
    for (final (chat, path) in [('#cats', '/c/a.png'), ('#dogs', '/n/a.png')]) {
      await loaded(chat, 'a');
      await loaded(chat, 'b');
      await rig.gate.fetch(rig.media.emojiAt(chat, 'a')!);
      expect(rig.requested.last, path);
    }
    expect(rig.media.emojiAt('#cats', 'c'), isNull);
  });

  test('a file with several packs gives the emoji of all', () async {
    rig.serve(
      '/net.json',
      '[{"emoji": {"a": {"url": "a.png"}}}, {"emoji": {"b": {"url": "b.png"}}}]'
          .codeUnits,
    );
    rig.media.usePacks(network: '$files/net.json', chats: const {});
    await loaded('#cats', 'a');
    await loaded('#cats', 'b');
  });

  for (final (what, content) in [
    ('that is not JSON', 'hello'),
    ('of another shape', '[1, {"emoji": 2}, {"emoji": {"a": 3}}]'),
    ('that is gone', null),
  ]) {
    test('a list of emoji $what is asked for once', () async {
      if (content != null) rig.serve('/net.json', content.codeUnits);
      rig.media.usePacks(network: '$files/net.json', chats: const {});
      for (var i = 0; i < 20; i++) {
        expect(rig.media.emojiAt('#cats', 'a'), isNull);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(rig.requested, ['/net.json']);
    });
  }

  test('the emoji of a stranger are never asked for', () async {
    rig.media.usePacks(network: '$stranger/net.json', chats: const {});
    expect(rig.media.emojiAt('#cats', 'a'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(rig.canary.heardNothing, isTrue);
  });

  test('the list of the network stays while we do not hear of one', () {
    rig.media.usePacks(network: '$files/net.json', chats: const {});
    expect(changes, 1);
    rig.media.usePacks(network: null, chats: const {});
    rig.media.usePacks(network: '$files/net.json', chats: const {});
    expect(changes, 1);
  });

  test('a file host that goes away takes its pictures along', () {
    final link = ChatLink.parse('$files/a.png')!;
    expect(rig.media.mediaAt('#tea', link), isNotNull);
    rig.values.of(Setting.fileHosts, server: 'net').value = const [];
    expect(rig.media.mediaAt('#tea', link), isNull);
    expect(changes, 1);
  });

  test('what the reader loads stays, and only that', () {
    rig.values.of(Setting.mediaLevel).value = MediaLevel.off;
    final link = ChatLink.parse('$stranger/a.png')!;
    rig.media.loaderOf('#tea', link)!();
    expect(rig.media.mediaAt('#tea', link)!.tries, 1);
    expect(
      rig.media.mediaAt('#tea', ChatLink.parse('$stranger/b.png')!),
      isNull,
    );
  });

  test('an encrypted chat shows its links only', () {
    rig.values.of(Setting.mediaLevel).value = MediaLevel.external;
    rig.media
      ..usePacks(network: '$files/net.json', chats: const {})
      ..encrypted = {'ada'};
    final link = ChatLink.parse('$files/a.png')!;
    expect(rig.media.mediaAt('#tea', link), isNotNull);
    expect(rig.media.mediaAt('ada', link), isNull);
    expect(rig.media.loaderOf('ada', link), isNull);
    expect(rig.media.previewImageAt('ada', link.address), isNull);
    expect(rig.media.emojiAt('ada', 'a'), isNull);
  });

  test('what the reader loads of an encrypted file goes with the chat', () {
    final file = switch (rig
        .encrypted('a.png', onePixelPng, mime: 'image/png', host: stranger)
        .encryption) {
      MessageEncryptionFile(:final file) => file,
      _ => fail('no file'),
    };
    final link = ChatLink.parse(file.url)!;
    rig.media.encrypted = {'ada'};
    expect(rig.media.mediaAt('ada', link, file: file), isNull);
    rig.media.loaderOf('ada', link, file: file)!();
    expect(rig.media.mediaAt('ada', link, file: file), isNotNull);
    expect(rig.media.mediaAt('ada', link), isNull);
    expect(rig.media.mediaAt('#tea', link, file: file), isNull);
    rig.media.close('ada');
    expect(rig.media.mediaAt('ada', link, file: file), isNull);
  });

  group('a chat without a history', () {
    late ChatLink link;
    Future<void> load(String chat) =>
        rig.gate.fetch(rig.media.mediaAt(chat, link)!.url);

    setUp(() {
      link = ChatLink.parse('$files/a.png')!;
      rig.serve('/a.png', onePixelPng);
      rig.values.of(Setting.keepHistory).value = false;
    });

    test('takes its pictures with it, and nothing else', () async {
      await load('#tea');
      await load('#milk');
      rig.media.close('#tea');
      await pumpEventQueue();
      await load('#milk');
      expect(rig.requested, hasLength(2));
      await load('#tea');
      expect(rig.requested, hasLength(3));
    });

    test('takes along what the reader allowed', () {
      rig.values.of(Setting.mediaLevel).value = MediaLevel.off;
      rig.media.loaderOf('#tea', link)!();
      rig.media.loaderOf('#milk', link)!();
      rig.media.close('#tea');
      expect(rig.media.mediaAt('#tea', link), isNull);
      expect(rig.media.mediaAt('#milk', link), isNotNull);
    });

    test('and one with a history keeps them', () async {
      rig.values.of(Setting.keepHistory).value = true;
      await load('#tea');
      rig.media.close('#tea');
      await pumpEventQueue();
      await load('#tea');
      expect(rig.requested, hasLength(1));
    });
  });

  test('a host in the home of the reader cannot be asked for', () {
    final link = ChatLink.parse('http://192.168.1.1/a.png')!;
    expect(rig.media.loaderOf('#tea', link), isNull);
  });
}
