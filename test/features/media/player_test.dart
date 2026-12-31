import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/media/player/full_screen_video.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/mini_player.dart';
import 'package:obby_mobile/features/media/player/player_sight.dart';
import 'package:obby_mobile/features/media/player/sound_row.dart';
import 'package:obby_mobile/features/media/player/video_box.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';

import '../../../tool/demo/messages.dart';
import '../../data/net/sample_files.dart';
import 'media_rig.dart';

final Uint8List _mp3 = bytesOf(['ID3', List.filled(600, 0)]);
final Uint8List _mp4 = bytesOf([big32(24), 'ftypisom', List.filled(600, 0)]);

void main() {
  /// Taps play in the only [row] and waits until it does.
  Future<void> play(
    WidgetTester tester,
    MediaRig rig, [
    Type row = SoundRow,
  ]) async {
    await tester.tap(
      find.descendant(of: find.byType(row), matching: find.byTooltip('Play')),
    );
    await rig.until(tester, () => rig.players.isPlaying);
    await tester.pump();
  }

  testMedia('a sound loads and plays with a tap, and not before', (
    tester,
    rig,
  ) async {
    rig.serve('/a.mp3', _mp3);
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    expect(find.byType(SoundRow), findsOne);
    expect(find.byType(MessageText), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(rig.canary.heardNothing, isTrue);

    final size = tester.getSize(find.byType(SoundRow));
    await play(tester, rig);
    expect(rig.requested, ['/a.mp3']);
    expect(rig.players.opened.single.scheme, 'file');
    expect(find.text('0:00 / 1:05'), findsOne);
    expect(tester.getSize(find.byType(SoundRow)), size);

    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(rig.players.isPlaying, isFalse);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(rig.players.isPlaying, isTrue);
  });

  testMedia('a sound can be paused while the player reads', (
    tester,
    rig,
  ) async {
    rig.serve('/a.mp3', _mp3);
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await play(tester, rig);
    Future<void> read({required bool isReading}) async {
      rig.players.read(isReading: isReading);
      await tester.pump();
      await tester.pump();
    }

    await read(isReading: true);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(find.byTooltip('Play'), findsOne);
    await read(isReading: false);
    expect(find.byTooltip('Play'), findsOne);

    await tester.tap(find.byTooltip('Play'));
    await read(isReading: true);
    await read(isReading: false);
    expect(find.byTooltip('Pause'), findsOne);
  });

  testMedia('a voice message is called that, and other files by their name', (
    tester,
    rig,
  ) async {
    await rig.show(tester, [
      demoMessage('iris', '$files/voice-message-2026-03-14-093000.webm'),
      demoMessage('theo', '$files/voice-memo.mp3'),
    ]);
    expect(find.text('Voice message'), findsOne);
    expect(find.text('voice-memo.mp3'), findsOne);
  });

  testMedia('a name that only the file host made is not shown', (
    tester,
    rig,
  ) async {
    const name = '1798728829091898719-8f7d8c2e';
    rig.serve('/$name.aac', _mp3);
    await rig.show(tester, [
      demoMessage('iris', '$files/$name.aac'),
      demoMessage('theo', '$files/$name.mp4'),
    ]);
    expect(find.text('Audio'), findsOne);
    expect(find.text('Video'), findsOne);
    expect(find.textContaining(name), findsNothing);
    expect(find.bySemanticsLabel(RegExp(name)), findsNothing);
  });

  testMedia('a sound can be moved to another time', (tester, rig) async {
    rig.serve('/a.mp3', _mp3);
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await play(tester, rig);
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.pump();
    expect(rig.players.position.inSeconds, closeTo(32, 2));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('0:3'), findsOne);
  });

  testMedia('one at a time plays, also of the same file', (tester, rig) async {
    rig.serve('/a.mp3', _mp3);
    await rig.show(tester, [
      demoMessage('iris', '$files/a.mp3', after: const Duration(minutes: 1)),
      demoMessage('theo', '$files/a.mp3', after: const Duration(minutes: 2)),
    ]);
    await tester.tap(find.byTooltip('Play').first);
    await rig.until(tester, () => rig.players.isPlaying);
    await tester.pump();
    expect(find.byTooltip('Pause'), findsOne);
    await tester.tap(find.byTooltip('Play'));
    await rig.until(tester, () => rig.players.opened.length == 2);
    await rig.until(tester, () => rig.players.isPlaying);
    await tester.pump();
    expect(rig.players.alive, 1);
    expect(find.byTooltip('Pause'), findsOne);
    expect(rig.requested, ['/a.mp3']);
  });

  testMedia('what played to its end can be played again', (tester, rig) async {
    rig.serve('/a.mp3', _mp3);
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await play(tester, rig);
    rig.players.end();
    await rig.until(tester, () => rig.player.playable == null);
    expect(rig.players.alive, 0);
    await play(tester, rig);
    expect(rig.requested, ['/a.mp3']);
  });

  testMedia('a file that does not say its length plays without one', (
    tester,
    rig,
  ) async {
    rig
      ..serve('/a.mp3', _mp3)
      ..players.length = const Duration(milliseconds: 1);
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await play(tester, rig);
    rig.players.position = const Duration(minutes: 61, seconds: 5);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('1:01:05'), findsOne);
    expect(find.byType(Slider), findsNothing);
    expect(rig.players.isPlaying, isTrue);
  });

  testMedia('a load that takes long can be stopped', (tester, rig) async {
    rig.answers['/a.mp3'] = (request) => request.response.done;
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.tap(find.byTooltip('Stop'));
    await tester.pump();
    expect(find.byTooltip('Play'), findsOne);
    expect(rig.player.playable, isNull);
  });

  group('a video', () {
    testMedia('plays in its box, which stays as it is', (tester, rig) async {
      rig
        ..serve('/a.mp4', _mp4)
        ..players.size = const Size(300, 900);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp4')]);
      final size = tester.getSize(find.byType(VideoBox));
      await play(tester, rig, VideoBox);
      expect(tester.getSize(find.byType(VideoBox)), size);
    });

    testMedia('goes on where it is over the whole screen, and back', (
      tester,
      rig,
    ) async {
      rig
        ..serve('/a.mp4', _mp4)
        ..players.size = const Size(640, 360);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp4')]);
      await play(tester, rig, VideoBox);
      await tester.tap(find.byTooltip('Watch full screen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(FullScreenVideo), findsOne);
      expect(find.byTooltip('Share'), findsOne);
      expect(find.byTooltip('Copy'), findsNothing);
      await tester.tap(find.byTooltip('Exit full screen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(FullScreenVideo), findsNothing);
      expect(rig.players.isPlaying, isTrue);
      expect(rig.players.opened, hasLength(1));
    });

    testMedia('leaves the whole screen when it is over', (tester, rig) async {
      rig
        ..serve('/a.mp4', _mp4)
        ..players.size = const Size(640, 360);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp4')]);
      await play(tester, rig, VideoBox);
      await tester.tap(find.byTooltip('Watch full screen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      rig.players.end();
      await rig.until(
        tester,
        () => find.byType(FullScreenVideo).evaluate().isEmpty,
      );
    });

    testMedia('hides its controls until somebody touches it', (
      tester,
      rig,
    ) async {
      rig
        ..serve('/a.mp4', _mp4)
        ..players.size = const Size(640, 360);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp4')]);
      await play(tester, rig, VideoBox);
      double shown() =>
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
      expect(shown(), 1);
      await tester.pump(const Duration(seconds: 4));
      expect(shown(), 0);
      await tester.tapAt(tester.getCenter(find.byType(VideoBox)));
      await tester.pump();
      expect(shown(), 1);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump(const Duration(seconds: 4));
      expect(shown(), 1);
    });
  });

  testMedia('a sound of a stranger loads after two taps', (tester, rig) async {
    rig.serve('/a.mp3', _mp3);
    await rig.show(tester, [demoMessage('mallory', '$stranger/a.mp3')]);
    expect(find.byType(SoundRow), findsNothing);
    await tester.tapOnText(find.textRange.ofSubstring('.example'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in chat'));
    await tester.pumpAndSettle();
    expect(find.byType(SoundRow), findsOne);
    expect(rig.canary.heardNothing, isTrue);
    await play(tester, rig);
    expect(rig.requested, ['/a.mp3']);
  });

  testMedia('an encrypted message plays nothing', (tester, rig) async {
    rig.media.encrypted = {'#general'};
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3 $files/a.mp4')]);
    expect(find.byType(SoundRow), findsNothing);
    expect(find.byType(VideoBox), findsNothing);
  });

  group('a file', () {
    testMedia('this device cannot play opens in another app', (
      tester,
      rig,
    ) async {
      final shared = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          shared.add((call.arguments as Map)['mimeTypes']);
          return 'ok';
        },
      );
      rig
        ..serve('/a.webm', webmSound(tracks: [webmTrack(codec: 'V_VP8')]))
        ..players.canPlay = false;
      await rig.show(tester, [demoMessage('iris', '$files/a.webm')]);
      await tester.tap(find.byTooltip('Play'));
      const reason = 'This device cannot play this file';
      await rig.until(tester, () => find.text(reason).evaluate().isNotEmpty);
      await rig.until(tester, () => rig.players.alive == 0);
      await tester.tap(find.text('Open in another app'));
      await rig.until(tester, () => shared.isNotEmpty);
      expect(shared, [
        ['video/webm'],
      ]);
    });

    testMedia('that turns out to be something else is not played', (
      tester,
      rig,
    ) async {
      rig.serve('/a.mp3', onePixelPng);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
      await tester.tap(find.byTooltip('Play'));
      await rig.until(tester, () => rig.player.state is PlayRefused);
      expect(rig.players.opened, isEmpty);
    });

    testMedia('that breaks while it plays says so', (tester, rig) async {
      rig.serve('/a.mp3', _mp3);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
      await play(tester, rig);
      rig.players.fail();
      await rig.until(tester, () => rig.player.state is PlayRefused);
      await rig.until(tester, () => rig.players.alive == 0);
    });

    testMedia('that did not come can be asked for again', (tester, rig) async {
      rig.answers['/a.mp3'] = (request) async =>
          request.response.statusCode = 502;
      await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
      await tester.tap(find.byTooltip('Play'));
      await rig.until(tester, () => rig.player.state is PlayNotLoaded);
      await tester.pump();
      expect(find.text('Could not load this file'), findsOne);
      rig.serve('/a.mp3', _mp3);
      await tester.tap(find.text('Try again'));
      await rig.until(tester, () => rig.players.isPlaying);
    });

    testMedia('that is large says its size before it loads', (
      tester,
      rig,
    ) async {
      rig.answers['/a.mp4'] = (request) async {
        request.response
          ..bufferOutput = false
          ..contentLength = 60 << 20
          ..add(_mp4);
        await request.response.done;
      };
      await rig.show(tester, [demoMessage('iris', '$files/a.mp4')]);
      await tester.tap(find.byTooltip('Play'));
      await rig.until(tester, () => rig.player.state is PlayNotLoaded);
      await tester.pump();
      rig.serve('/a.mp4', _mp4);
      await tester.tap(find.text('Load 60 MB'));
      await rig.until(tester, () => rig.players.isPlaying);
    });
  });

  group('the mini player', () {
    List<ChatMessage> longChat(String address) => [
      demoMessage('iris', address),
      for (var i = 0; i < 40; i++) demoMessage('theo', 'line $i'),
    ];

    Future<void> scroll(WidgetTester tester, double by) async {
      await tester.drag(find.byType(ListView), Offset(0, by));
      await tester.pump();
      await tester.pump();
    }

    testMedia('shows what plays once its message is out of sight', (
      tester,
      rig,
    ) async {
      rig.serve('/a.mp3', _mp3);
      await rig.show(tester, longChat('$files/a.mp3'));
      await play(tester, rig);
      Finder strip(Finder it) =>
          find.descendant(of: find.byType(MiniPlayer), matching: it);
      expect(strip(find.text('a.mp3')), findsNothing);
      await scroll(tester, -400);
      expect(strip(find.text('a.mp3')), findsOne);
      expect(tester.getSize(strip(find.byType(Material)).first).height, 48);
      expect(rig.players.isPlaying, isTrue);

      await tester.tap(strip(find.text('a.mp3')));
      expect(rig.shown.single.media.message.text, '$files/a.mp3');
      await scroll(tester, 400);
      expect(strip(find.text('a.mp3')), findsNothing);

      await scroll(tester, -2000);
      await tester.tap(strip(find.byTooltip('Pause')));
      await tester.pump();
      expect(rig.players.isPlaying, isFalse);
      await tester.tap(strip(find.byTooltip('Stop')));
      await tester.pump();
      expect(strip(find.byType(Material)), findsNothing);
      await rig.until(tester, () => rig.players.alive == 0);
    });

    testMedia('goes on when the chat is gone', (tester, rig) async {
      rig
        ..serve('/a.mp4', _mp4)
        ..players.size = const Size(640, 360);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp4')]);
      await play(tester, rig, VideoBox);
      await rig.show(tester, [demoMessage('theo', 'another chat')]);
      await tester.pump();
      expect(rig.players.isPlaying, isTrue);
      expect(find.text('a.mp4'), findsOne);
      await tester.tap(find.bySemanticsLabel('Watch full screen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(FullScreenVideo), findsOne);
    });
  });

  testMedia('a message that is drawn anew stays in sight', (tester, rig) async {
    rig.serve('/a.mp3', _mp3);
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await play(tester, rig);
    for (final key in ['one', 'two']) {
      await tester.pumpWidget(
        PlayerSight(
          rig.player.playable!,
          key: ValueKey(key),
          player: rig.player,
          child: const SizedBox(),
        ),
      );
      await tester.pump();
      expect(rig.player.isInSight.value, isTrue);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(rig.player.isInSight.value, isFalse);
  });

  for (final (keeps, what) in [(true, 'goes on'), (false, 'ends')]) {
    testMedia('a sound $what with its chat when history is kept: $keeps', (
      tester,
      rig,
    ) async {
      rig.values.of(Setting.keepHistory).value = keeps;
      rig.serve('/a.mp3', _mp3);
      await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
      await play(tester, rig);
      rig.chat.close();
      expect(rig.player.playable == null, !keeps);
    });
  }
}
