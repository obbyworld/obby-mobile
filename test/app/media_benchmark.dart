import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/chat_view.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import '../features/media/media_rig.dart';
import 'live_app.dart';

const _messages = 500;
const _pictures = 200;

/// Scrolls through a chat of [_messages] of which [_pictures] are photos of 12
/// megapixels, and through one of text alone. Run it with
/// `flutter test test/app/media_benchmark.dart`.
void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  for (final (name, hasPictures) in [
    ('text alone, while the app warms up', false),
    ('with pictures', true),
    ('text alone', false),
  ]) {
    testWidgets(name, (tester) async {
      final photos = [
        for (final size in const [Size(4000, 3000), Size(3000, 4000)])
          await _photo(size),
      ];
      final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => host.close(force: true));
      host.defaultResponseHeaders.clear();
      var served = 0;
      host.listen((request) {
        final photo = photos[served++ % photos.length];
        request.response
          ..contentLength = photo.length
          ..add(photo);
        unawaited(request.response.close());
      });
      final files = 'http://127.0.0.1:${host.port}';

      final tea = HistoryServer()..add(_messages);
      if (hasPictures) {
        for (var i = 0; i < _pictures; i++) {
          final at = i * _messages ~/ _pictures;
          final (:id, :time, :nick, text: _) = tea.said[at];
          tea.said[at] = (
            id: id,
            time: time,
            nick: nick,
            text: '$files/$i.jpg',
          );
        }
      }
      final server = await ScriptedServer.start(
        offers: HistoryServer.offers,
        answer: (client, line) {
          if (line.startsWith('USER')) {
            client.say(
              ':irc.test 005 maya draft/FILEHOST=$files :are supported',
            );
          }
          return tea.answer(client, line);
        },
      );
      await tester.open(
        await phoneOn(
          server.port,
          change: (values) =>
              values.of(Setting.openChat, server: 'one').value = '#tea',
        ),
      );
      await tester.until(
        () => find.textContaining('500').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(seconds: 1));

      final cache = PaintingBinding.instance.imageCache;
      final startMemory = ProcessInfo.currentRss;
      final frames = <FrameTiming>[];
      var mostMemory = 0;
      var mostCached = 0;
      var mostShown = 0;
      void onFrames(List<FrameTiming> timings) {
        frames.addAll(timings);
        mostMemory = max(mostMemory, ProcessInfo.currentRss);
        mostCached = max(mostCached, cache.currentSizeBytes);
        mostShown = max(
          mostShown,
          find.byType(ChatPicture, skipOffstage: false).evaluate().length,
        );
      }

      SchedulerBinding.instance.addTimingsCallback(onFrames);
      var flings = 0;
      while (find.textContaining('beginning').evaluate().isEmpty) {
        expect(flings++, lessThan(200));
        await tester.fling(find.byType(ChatView), const Offset(0, 400), 3000);
        await tester.pump(const Duration(milliseconds: 600));
      }
      await tester.pump(const Duration(seconds: 2));
      SchedulerBinding.instance.removeTimingsCallback(onFrames);

      final times = [
        for (final frame in frames) frame.buildDuration.inMicroseconds / 1000,
      ]..sort();
      double at(double part) => times[(times.length * part).floor()];
      int longerThan(double limit) => times.where((it) => it > limit).length;
      String mb(int bytes) => (bytes / 1e6).toStringAsFixed(0);
      debugPrint(
        '${times.length} frames in $flings flings, build median '
        '${at(0.5).toStringAsFixed(1)} ms, 99 % ${at(0.99).toStringAsFixed(1)} '
        'ms, slowest ${times.last.toStringAsFixed(1)} ms, over 8 ms '
        '${longerThan(8)}, over 16 ms ${longerThan(16)}; asked for $served '
        'photos of ${mb(photos.first.length)} MB, at most $mostShown on the '
        'screen; memory from ${mb(startMemory)} to at most ${mb(mostMemory)} '
        'MB, of which decoded pictures at most ${mb(mostCached)} MB',
      );
      await tester.leave();
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}

/// A JPEG with noise in it, so that it is as large as one from a camera.
Future<List<int>> _photo(Size size) async {
  final folder = await Directory.systemTemp.createTemp('photo');
  try {
    final plain = File('${folder.path}/a.png');
    await plain.writeAsBytes(await paintedPicture(size, grain: 60000));
    final made = await Process.run('sips', [
      '-s', 'format', 'jpeg', '-s', 'formatOptions', '85', //
      plain.path, '--out', '${folder.path}/a.jpg',
    ]);
    if (made.exitCode != 0) throw StateError('sips: ${made.stderr}');
    return await File('${folder.path}/a.jpg').readAsBytes();
  } finally {
    await folder.delete(recursive: true);
  }
}
