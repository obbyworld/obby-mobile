import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/gated_image.dart';

import '../../../tool/leak_chat/canary.dart';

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

  GatedImage image({int longestSide = 50}) => GatedImage(
    (allowOnce(
      ChatLink.parse('https://files.example.test/a.png')!,
      MediaUse.media,
      GateContext(server: 'net', level: MediaLevel.off),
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
    expect(canary.requests, hasLength(1));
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
