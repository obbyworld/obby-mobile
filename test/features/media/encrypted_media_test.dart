import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/file_row.dart';

import '../../../tool/demo/messages.dart';
import '../../data/net/sample_files.dart';
import 'media_rig.dart';

final Uint8List _mp3 = bytesOf(['ID3', List.filled(600, 0)]);
const _changed = 'This file was changed';

void main() {
  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  Future<Uint8List> landscape(WidgetTester tester) async =>
      (await tester.runAsync(() => paintedPicture(const Size(400, 300))))!;

  testMedia('an encrypted picture is shown with its caption', (
    tester,
    rig,
  ) async {
    rig.media.encrypted = {'#general'};
    await rig.show(tester, [
      rig.encrypted(
        'cat.png',
        await landscape(tester),
        mime: 'image/png',
        caption: 'My cat',
        msgid: 'cat',
      ),
      demoMessage('theo', 'nice', replyTo: 'cat'),
    ]);
    expect(find.textContaining('My cat'), findsOne);
    await rig.pictures(tester, 2);
    expect(
      find.descendant(
        of: find.byType(ReplyQuote),
        matching: find.byType(SmallPicture),
      ),
      findsOne,
    );
    expect(rig.requested, ['/cat.png.obb']);
  });

  testMedia('an encrypted picture opens in the viewer, and never its address', (
    tester,
    rig,
  ) async {
    await rig.show(tester, [
      rig.encrypted('cat.png', await landscape(tester), mime: 'image/png'),
    ]);
    await rig.pictures(tester, 1);
    await tester.tap(find.byType(ChatPicture));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Share'), findsOne);
    expect(find.byTooltip('Open link'), findsNothing);
    expect(rig.requested, ['/cat.png.obb']);
  });

  testMedia('a picture that was changed is not shown, and says so', (
    tester,
    rig,
  ) async {
    await rig.show(tester, [
      rig.encrypted(
        'cat.png',
        await landscape(tester),
        mime: 'image/png',
        isAltered: true,
      ),
    ]);
    await rig.until(tester, () => shows(_changed));
    expect(rig.kept, isEmpty);
    await tester.tap(find.byType(ChatPicture));
    await rig.until(tester, () => rig.requested.length == 2);
    await rig.until(tester, () => shows(_changed));
  });

  /// The types of the files that the reader shares.
  List<Object?> listen(WidgetTester tester) {
    final shared = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shared.addAll((call.arguments as Map)['mimeTypes'] as List);
        return 'ok';
      },
    );
    return shared;
  }

  testMedia('a name that only a file host made is not shown', (
    tester,
    rig,
  ) async {
    const name = '1798728829091898719-8f7d8c2e';
    await rig.show(tester, [
      rig.encrypted('$name.png', await landscape(tester), mime: 'image/png'),
      rig.encrypted('$name.mp3', _mp3, mime: 'audio/mpeg'),
    ]);
    expect(find.bySemanticsLabel('Image'), findsOne);
    expect(find.text('Audio'), findsOne);
    expect(find.textContaining(name), findsNothing);
    expect(find.bySemanticsLabel(RegExp(name)), findsNothing);
  });

  testMedia('what says it is a picture and is none can be shared', (
    tester,
    rig,
  ) async {
    final shared = listen(tester);
    await rig.show(tester, [
      rig.encrypted(
        'plan.dwg',
        utf8.encode('AC1032'),
        mime: 'image/vnd.dwg',
        caption: 'the plan',
      ),
    ]);
    await rig.until(
      tester,
      () => find.byTooltip('Share').evaluate().isNotEmpty,
    );
    expect(find.byType(FileRow), findsOne);
    expect(find.text('plan.dwg'), findsOne);
    await tester.tap(find.byTooltip('Share'));
    await rig.until(tester, () => shared.isNotEmpty);
    expect(shared, ['image/vnd.dwg']);
    expect(rig.requested, ['/plan.dwg.obb']);
  });

  for (final (name, head, mime, isShared) in [
    ('old.avi', 'RIFF____AVI LIST', 'video/x-msvideo', 'video/x-msvideo'),
    // The names that we know do not tell what this one is.
    ('memo.amr', '#!AMR', 'audio/amr', 'application/octet-stream'),
  ]) {
    testMedia('$name goes to another app', (tester, rig) async {
      final shared = listen(tester);
      await rig.show(tester, [
        rig.encrypted(name, utf8.encode(head), mime: mime),
      ]);
      await tester.tap(find.byTooltip('Play'));
      await rig.until(tester, () => shows('Open in another app'));
      await tester.tap(find.text('Open in another app'));
      await rig.until(tester, () => shared.isNotEmpty);
      expect(shared, [isShared]);
      expect(rig.requested, ['/$name.obb']);
    });
  }

  testMedia('a file that moved to a stranger asks about the new address', (
    tester,
    rig,
  ) async {
    final shared = listen(tester);
    final message = rig.encrypted(
      'notes.txt',
      utf8.encode('hello'),
      mime: 'text/plain',
    );
    final answer = rig.answers['/notes.txt.obb']!;
    rig.answers['/moved'] = answer;
    rig.answers['/notes.txt.obb'] = (request) async => request.response
      ..statusCode = 302
      ..headers.set('location', '$stranger/moved');
    await rig.show(tester, [message]);
    await tester.tap(find.byTooltip('Share'));
    await rig.until(
      tester,
      () => find.textContaining('stranger').evaluate().isNotEmpty,
    );
    expect(rig.requested, ['/notes.txt.obb']);
    await tester.tap(find.text('Show in chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Share'));
    await rig.until(tester, () => shared.isNotEmpty);
    expect(rig.requested, ['/notes.txt.obb', '/moved']);
  });

  testMedia('an encrypted voice message plays', (tester, rig) async {
    await rig.show(tester, [
      rig.encrypted('voice-message-1.mp3', _mp3, mime: 'audio/mpeg'),
    ]);
    expect(find.text('Voice message'), findsOne);
    expect(find.bySemanticsLabel(RegExp('voice-message-1.mp3')), findsOne);
    expect(rig.canary.heardNothing, isTrue);
    await tester.tap(find.byTooltip('Play'));
    await rig.until(tester, () => rig.players.isPlaying);
  });

  testMedia('a sound that was changed does not play', (tester, rig) async {
    await rig.show(tester, [
      rig.encrypted('a.mp3', _mp3, mime: 'audio/mpeg', isAltered: true),
    ]);
    await tester.tap(find.byTooltip('Play'));
    await rig.until(tester, () => shows(_changed));
    expect(rig.players.opened, isEmpty);
    expect(find.text('Try again'), findsOne);
  });

  testMedia('any other file loads when the reader shares it', (
    tester,
    rig,
  ) async {
    final shared = listen(tester);
    await rig.show(tester, [
      rig.encrypted('notes.txt', utf8.encode('hello'), mime: 'text/plain'),
      rig.encrypted('map.svg', utf8.encode('<svg/>'), mime: 'image/svg+xml'),
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.canary.heardNothing, isTrue);
    await tester.tap(find.byTooltip('Share').first);
    await rig.until(tester, () => shared.isNotEmpty);
    expect(shared, ['text/plain']);
    expect(rig.requested, ['/notes.txt.obb']);
  });

  testMedia('a file goes on when its row leaves, and says nothing', (
    tester,
    rig,
  ) async {
    final shared = listen(tester);
    final message = rig.encrypted(
      'notes.txt',
      utf8.encode('hello'),
      mime: 'text/plain',
    );
    final answer = rig.answers['/notes.txt.obb']!;
    final isFree = Completer<void>();
    rig.answers['/notes.txt.obb'] = (request) =>
        isFree.future.then((_) => answer(request));
    await rig.show(tester, [message]);
    await tester.tap(find.byTooltip('Share'));
    await rig.until(tester, () => rig.requested.isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    isFree.complete();
    await rig.until(tester, () => rig.kept.length == 1);
    await rig.show(tester, [message]);
    expect(shared, isEmpty);
    await tester.tap(find.byTooltip('Share'));
    await rig.until(tester, () => shared.isNotEmpty);
    expect(rig.requested, ['/notes.txt.obb']);
  });

  testMedia('a file that was changed is not shared', (tester, rig) async {
    await rig.show(tester, [
      rig.encrypted(
        'notes.txt',
        utf8.encode('hello'),
        mime: 'text/plain',
        isAltered: true,
      ),
    ]);
    await tester.tap(find.byTooltip('Share'));
    await rig.until(tester, () => shows(_changed));
    expect(find.byTooltip('Share'), findsOne);
  });

  for (final (what, host, level) in [
    ('of a stranger', stranger, MediaLevel.safe),
    ('while media is off', files, MediaLevel.off),
  ]) {
    testMedia('a picture $what loads after a tap', (tester, rig) async {
      rig.values.of(Setting.mediaLevel).value = level;
      await rig.show(tester, [
        rig.encrypted(
          'cat.png',
          await landscape(tester),
          mime: 'image/png',
          host: host,
        ),
      ]);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('cat.png'), findsOne);
      expect(rig.canary.heardNothing, isTrue);
      await tester.tap(find.textContaining('Load from'));
      await rig.pictures(tester, 1);
      expect(rig.requested, ['/cat.png.obb']);
    });
  }

  testMedia('a file at an address we never contact offers nothing', (
    tester,
    rig,
  ) async {
    await rig.show(tester, [
      rig.encrypted(
        'cat.png',
        onePixelPng,
        mime: 'image/png',
        host: 'https://192.168.1.1',
      ),
    ]);
    expect(find.text('cat.png'), findsOne);
    expect(find.text('Could not load this file'), findsOne);
    expect(find.textContaining('Load from'), findsNothing);
  });

  testMedia('the files of a chat go when it closes, also those that play', (
    tester,
    rig,
  ) async {
    await rig.paint(tester, '/open.png', const Size(400, 300));
    await rig.show(tester, [
      demoMessage('theo', '$files/open.png'),
      rig.encrypted('cat.png', await landscape(tester), mime: 'image/png'),
      rig.encrypted('a.mp3', _mp3, mime: 'audio/mpeg'),
    ]);
    await rig.pictures(tester, 2);
    await tester.tap(find.byTooltip('Play'));
    await rig.until(tester, () => rig.players.isPlaying);
    expect(rig.kept, hasLength(3));
    await tester.pumpWidget(const SizedBox());
    final decoded = PaintingBinding.instance.imageCache;
    expect(decoded.currentSize, 2);
    rig.chat.close();
    expect(decoded.currentSize, 1);
    expect(rig.player.playable, isNull);
    await rig.until(tester, () => rig.kept.length == 1);
  });
}
