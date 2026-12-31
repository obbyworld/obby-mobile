@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/media/player/full_screen_video.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/viewer/media_actions.dart';

import '../../../tool/demo/messages.dart';
import '../../data/net/sample_files.dart';
import 'media_rig.dart';

const _sound = '$files/voice-message-2026-03-14-093000.mp3';
const _video = '$files/holiday.mp4';
const _broken = '$files/broken.mp3';
const _expired = '$files/expired.mp4';

void main() {
  setUpAll(loadFonts);

  const phone = Size(360, 1000);
  for (final (look, playing, size, brightness, scale, language) in [
    ('sound_dark', _sound, phone, Brightness.dark, 1.0, 'en'),
    ('sound_light', _sound, phone, Brightness.light, 1.0, 'en'),
    ('sound_right_to_left', _sound, phone, Brightness.light, 1.0, 'ja'),
    ('video_dark', _video, phone, Brightness.dark, 1.0, 'en'),
    (
      'video_tablet',
      _video,
      const Size(1180, 820),
      Brightness.light,
      1.0,
      'en',
    ),
    ('broken_light', _broken, phone, Brightness.light, 1.0, 'en'),
    ('expired_dark', _expired, phone, Brightness.dark, 1.0, 'en'),
    ('sound_large', _sound, const Size(320, 1700), Brightness.dark, 2.0, 'de'),
    (
      'broken_large',
      _broken,
      const Size(320, 1700),
      Brightness.dark,
      2.0,
      'de',
    ),
  ]) {
    testMedia(look, (tester, rig) async {
      _serve(rig);
      await rig.show(
        tester,
        [
          demoMessage('iris', _sound, after: const Duration(minutes: 1)),
          demoMessage(
            'theo',
            'Look $_video',
            after: const Duration(minutes: 2),
          ),
          demoMessage(
            'ada',
            '$files/huge.gif',
            after: const Duration(minutes: 3),
          ),
          demoMessage('ada', _broken, after: const Duration(minutes: 4)),
          demoMessage('ada', _expired, after: const Duration(minutes: 5)),
        ],
        size: size,
        brightness: brightness,
        textScale: scale,
        language: language,
        direction: look.endsWith('right_to_left')
            ? TextDirection.rtl
            : TextDirection.ltr,
      );
      await rig.until(tester, () => _areActionsReady(tester));
      await _play(tester, rig, playing);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/player_$look.png'),
      );
    });
  }

  for (final (look, playing, size, scale) in [
    ('strip', _sound, const Size(360, 300), 1.0),
    ('strip_large', _video, const Size(320, 300), 2.0),
    ('strip_landscape', _video, const Size(800, 360), 1.0),
  ]) {
    testMedia(look, (tester, rig) async {
      _serve(rig);
      await rig.show(
        tester,
        [demoMessage('iris', playing)],
        size: size,
        textScale: scale,
      );
      await _play(tester, rig, playing);
      await rig.show(
        tester,
        [demoMessage('theo', 'Another chat')],
        size: size,
        textScale: scale,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/player_$look.png'),
      );
    });
  }

  for (final (look, size) in [
    ('full_phone', const Size(360, 640)),
    ('full_landscape', const Size(800, 360)),
  ]) {
    testMedia(look, (tester, rig) async {
      _serve(rig);
      await rig.show(tester, [demoMessage('iris', _video)], size: size);
      await _play(tester, rig, _video);
      await tester.tap(find.byTooltip('Watch full screen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(FullScreenVideo), findsOne);
      await rig.until(tester, () => _areActionsReady(tester));
      await tester.pump(const Duration(milliseconds: 300));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/player_$look.png'),
      );
    });
  }
}

void _serve(MediaRig rig) {
  rig
    ..serve(Uri.parse(_sound).path, bytesOf(['ID3', List.filled(600, 0)]))
    ..serve('/broken.mp3', bytesOf(['ID3', List.filled(700, 0)]))
    ..serve(
      '/holiday.mp4',
      bytesOf([big32(24), 'ftypisom', List.filled(600, 0)]),
    )
    ..serve('/huge.gif', gif(8000, 5001));
  rig.answers['/expired.mp4'] = (request) async =>
      request.response.statusCode = HttpStatus.notFound;
  rig.players
    ..size = const Size(640, 360)
    ..position = const Duration(seconds: 21);
}

bool _areActionsReady(WidgetTester tester) =>
    tester
        .widgetList<IconButton>(
          find.descendant(
            of: find.byType(MediaActions),
            matching: find.byType(IconButton),
          ),
        )
        .every((it) => it.onPressed != null) &&
    find.byType(MediaActions).evaluate().isNotEmpty;

Future<void> _play(WidgetTester tester, MediaRig rig, String address) async {
  final index = [_sound, _video, _broken, _expired].indexOf(address);
  final buttons = find.byIcon(Icons.play_arrow_rounded);
  final button = buttons.evaluate().length == 1 ? buttons : buttons.at(index);
  rig.players
    ..canPlay = address != _broken
    ..size = address == _video ? const Size(640, 360) : Size.zero;
  await tester.ensureVisible(button);
  await tester.tap(button);
  await rig.until(
    tester,
    () => switch (rig.player.state) {
      PlayReady() => rig.players.isPlaying,
      PlayLoading() => false,
      _ => true,
    },
  );
  await tester.pump(const Duration(milliseconds: 300));
}
