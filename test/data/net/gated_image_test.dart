import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/decoding_room.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/data/net/media_format.dart';

import '../../../tool/leak_chat/canary.dart';
import 'sample_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Canary canary;
  late Directory folder;
  late Gate gate;

  setUp(() async {
    canary = await Canary.start();
    folder = await Directory.systemTemp.createTemp('gate');
    gate = Gate(cacheDirectory: folder, network: canary.network);
  });
  tearDown(() async {
    gate.close();
    await canary.stop();
    await folder.delete(recursive: true);
  });

  GatedImage image({int longestSide = 50, Size? covering}) => GatedImage(
    covering: covering,
    (decide(
      ChatLink.parse('https://files.example.test/a.png')!,
      MediaUse.picture,
      GateContext(server: 'net', level: MediaLevel.external),
    ) as LoadIt).url,
    gate: gate,
    longestSide: longestSide,
  );

  Future<ui.Image> load(ImageProvider provider) {
    final loaded = Completer<ui.Image>();
    provider
        .resolve(ImageConfiguration.empty)
        .addListener(
          ImageStreamListener(
            (info, _) => loaded.complete(info.image),
            onError: loaded.completeError,
          ),
        );
    return loaded.future;
  }

  test('a large picture is decoded to the size it is shown at', () async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint());
    final large = await recorder.endRecording().toImage(400, 200);
    final bytes = await large.toByteData(format: ui.ImageByteFormat.png);
    canary.answer = (request) =>
        request.response.add(bytes!.buffer.asUint8List());
    final shown = await load(image());
    expect((shown.width, shown.height), (50, 25));
    final small = await load(image(longestSide: 1000));
    expect((small.width, small.height), (400, 200));
    final filling = await load(
      image(longestSide: 1000, covering: const Size(10, 100)),
    );
    expect((filling.width, filling.height), (200, 100));
    expect(canary.requests, hasLength(1));
  });

  Future<void> until(WidgetTester tester, bool Function() isRight) async {
    for (var round = 0; !isRight() && round < 200; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(isRight(), isTrue);
  }

  testWidgets('a picture that left the screen is no longer loaded', (
    tester,
  ) async {
    final hold = Completer<void>();
    canary.answer = (_) => hold.future;
    final cache = PaintingBinding.instance.imageCache;
    Widget show(int copies) => Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          for (var i = 0; i < copies; i++)
            Image(image: image(), errorBuilder: (_, _, _) => const Text('no')),
        ],
      ),
    );
    await tester.pumpWidget(show(2));
    await until(tester, () => canary.requests.isNotEmpty);
    await tester.pumpWidget(show(1));
    expect(cache.containsKey(image()), isTrue);
    await tester.pumpWidget(show(0));
    expect(cache.containsKey(image()), isFalse);

    // Asking again takes a new request, so the first one was given up.
    await tester.pumpWidget(show(1));
    await until(tester, () => canary.requests.length == 2);
    hold.complete();
    expect(tester.takeException(), isNull);
  });

  group('a picture is refused before it fills the memory:', () {
    final refused = throwsA(
      isA<GateException>().having(
        (e) => e.failure,
        'why',
        GateFailure.tooLarge,
      ),
    );

    test('through the gate', () async {
      canary.answer = (request) => request.response.add(gif(8000, 5001));
      await expectLater(load(image()), refused);
    });

    test('without a look at what the file says', () async {
      final opened = openPicture(
        GatedFile(
          File('${folder.path}/none'),
          MediaFormat.heic,
          size: const Size(6000, 4000),
        ),
        room: DecodingRoom(),
        longestSide: 50,
      );
      await expectLater(opened, refused);
    });

    for (final (name, bytes, isShown) in [
      ('over 40 megapixels', gif(8000, 5001), false),
      ('moving over 4 megapixels', gif(2000, 2001, frames: 2), false),
      ('over 500 frames', gif(1, 1, frames: 501), false),
      ('but not a large one that stands still', gif(2000, 2001), true),
      ('but not a moving one at the limit', gif(1, 1, frames: 500), true),
    ]) {
      test(name, () async {
        final file = await File('${folder.path}/a').writeAsBytes(bytes);
        final opened = openPicture(
          GatedFile(file, MediaFormat.gif),
          room: DecodingRoom(),
          longestSide: 50,
        );
        await expectLater(opened, isShown ? completes : refused);
      });
    }
  });

  test('a moving picture shows every frame', () async {
    final file = await File('${folder.path}/a')
        .writeAsBytes(gif(4, 4, frames: 3));
    final codec = await openPicture(
      GatedFile(file, MediaFormat.gif),
      room: DecodingRoom(),
      longestSide: 50,
    );
    for (var round = 0; round < 7; round++) {
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 4);
      frame.image.dispose();
    }
    codec.dispose();
  });

  test('a picture nobody waits for is not decoded', () async {
    final room = DecodingRoom();
    final file = await File('${folder.path}/a').writeAsBytes(onePixelPng);
    final codec = await openPicture(
      GatedFile(file, MediaFormat.png),
      room: room,
      longestSide: 50,
    );
    final hold = Completer<void>();
    unawaited(room.run(MediaFormat.png, null, () => hold.future));
    var isDecoded = false;
    unawaited(codec.getNextFrame().then((_) => isDecoded = true));
    codec.dispose();
    hold.complete();
    await room.run(MediaFormat.png, null, () async {});
    expect(isDecoded, isFalse);
  });

  /// The pictures in the memory, which each copy of one keeps there.
  Set<ui.Image> watchPictures() {
    final alive = Set<ui.Image>.identity();
    ui.Image.onCreate = alive.add;
    ui.Image.onDispose = alive.remove;
    addTearDown(() => ui.Image.onCreate = ui.Image.onDispose = null);
    return alive;
  }

  for (final (what, bytes) in [
    ('a picture', onePixelPng),
    ('a fast picture', gif(4, 4, frames: 3)),
    ('a slow picture', gif(4, 4, frames: 3, delay: 50)),
  ]) {
    test('$what that is dropped while it is decoded gives all back', () async {
      final alive = watchPictures();
      final room = DecodingRoom();
      final file = await File('${folder.path}/a').writeAsBytes(bytes);
      for (var round = 0; round < 20; round++) {
        final codec = await openPicture(
          GatedFile(file, MediaFormat.gif),
          room: room,
          longestSide: 50,
        );
        unawaited(codec.getNextFrame());
        await Future<void>.delayed(Duration(microseconds: 50 * round));
        codec.dispose();
      }
      await room.run(MediaFormat.png, null, () async {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(alive, isEmpty);
    });

    testWidgets('$what that left the screen gives all back', (tester) async {
      final alive = watchPictures();
      canary.answer = (request) => request.response.add(bytes);
      for (var round = 0; round < 5; round++) {
        await tester.pumpWidget(Image(image: image()));
        await until(tester, () => alive.isNotEmpty);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpWidget(const SizedBox());
        PaintingBinding.instance.imageCache.clear();
        // The cache gives them back after the next frame.
        tester.binding.scheduleFrame();
        await until(tester, () => alive.isEmpty);
      }
      gate.close();
      await tester.pump(const Duration(seconds: 20));
    });
  }

  testWidgets('a picture that pauses while it is decoded gives all back', (
    tester,
  ) async {
    final alive = watchPictures();
    canary.answer = (request) =>
        request.response.add(gif(4, 4, frames: 40, delay: 5));
    var shown = 0;
    final listener = ImageStreamListener((picture, _) {
      picture.dispose();
      shown++;
    });
    final stream = image().resolve(ImageConfiguration.empty)
      ..addListener(listener);
    final kept = stream.completer!.keepAlive();
    await until(tester, () => shown > 0);
    for (var round = 0; round < 10; round++) {
      stream
        ..removeListener(listener)
        ..addListener(listener);
      final before = shown;
      await until(tester, () => shown > before);
    }
    stream.removeListener(listener);
    kept.dispose();
    PaintingBinding.instance.imageCache.clear();
    tester.binding.scheduleFrame();
    await until(tester, () => alive.isEmpty);
    gate.close();
    await tester.pump(const Duration(seconds: 20));
  });

  test('a picture that failed can be asked for again', () async {
    await expectLater(
      load(image()),
      throwsA(
        isA<GateException>().having(
          (e) => e.failure,
          'why',
          GateFailure.noFile,
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(PaintingBinding.instance.imageCache.containsKey(image()), isFalse);
  });
}
