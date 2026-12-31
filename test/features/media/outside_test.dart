import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/features/media/player/sound_row.dart';
import 'package:obby_mobile/features/media/player/video_box.dart';
import 'package:video_player/video_player.dart';

import '../../../tool/demo/messages.dart';
import '../../data/net/sample_files.dart';
import 'media_rig.dart';

const _playing = 'world.obby.mobile/playing';
const _smallWindow = 'world.obby.mobile/small_window';

/// The system outside of the app: what we told it, and what it tells us.
extension on WidgetTester {
  List<MethodCall> listen(String channel, {Object? answer}) {
    final told = <MethodCall>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      MethodChannel(channel),
      (call) async {
        told.add(call);
        return answer;
      },
    );
    return told;
  }

  Future<void> say(String channel, String method, [Object? value]) async {
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      channel,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, value)),
      (_) {},
    );
    await pump();
  }

  Future<void> goHome() async {
    const <AppLifecycleState>[
      .inactive,
      .hidden,
      .paused,
    ].forEach(binding.handleAppLifecycleStateChanged);
    await pump(const Duration(seconds: 2));
  }

  Future<void> comeBack() async {
    const <AppLifecycleState>[
      .hidden,
      .inactive,
      .resumed,
    ].forEach(binding.handleAppLifecycleStateChanged);
    await pump();
  }
}

final class _NoStream extends Fake implements MediaStream;

void main() {
  testMedia('the menu of a message shares and saves its sound', (
    tester,
    rig,
  ) async {
    final saved = tester.listen('world.obby.mobile/downloads', answer: true);
    await findDownloads();
    saved.clear();
    rig.serve('/a.mp3', bytesOf(['ID3', List.filled(600, 0)]));
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await tester.longPress(find.text('a.mp3'));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOne);
    expect(rig.canary.heardNothing, isTrue);
    await tester.tap(find.text('Save'));
    await rig.until(tester, () => find.text('Saved').evaluate().isNotEmpty);
    expect(saved.single.arguments, containsPair('name', 'a.mp3'));
    expect(saved.single.arguments, containsPair('mimeType', 'audio/mpeg'));
  });

  testMedia('nothing offers to save where that cannot work', (
    tester,
    rig,
  ) async {
    tester.listen('world.obby.mobile/downloads');
    await findDownloads();
    await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
    await tester.longPress(find.text('a.mp3'));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOne);
    expect(find.text('Save'), findsNothing);
  });

  testMedia('a sound that cannot be saved says so', (tester, rig) async {
    tester.listen('world.obby.mobile/downloads', answer: true);
    await findDownloads();
    await rig.show(tester, [demoMessage('iris', '$files/gone.mp3')]);
    await tester.longPress(find.text('gone.mp3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await rig.until(
      tester,
      () => find.text('Could not save this file').evaluate().isNotEmpty,
    );
  });

  Future<void> play(WidgetTester tester, MediaRig rig, String name) async {
    rig
      ..serve('/a.mp3', bytesOf(['ID3', List.filled(600, 0)]))
      ..serve('/a.mp4', bytesOf([big32(24), 'ftypisom', List.filled(600, 0)]));
    await rig.show(tester, [demoMessage('iris', '$files/$name')]);
    await tester.tap(find.byTooltip('Play'));
    await rig.until(tester, () => rig.players.isPlaying);
    await tester.pump();
  }

  group('the system', () {
    testMedia('learns the name of the file and nothing about the chat', (
      tester,
      rig,
    ) async {
      final told = tester.listen(_playing);
      await play(tester, rig, 'a.mp3');
      expect(told.last.method, 'show');
      expect(told.last.arguments, {
        'title': 'a.mp3',
        'kind': 'Audio',
        'isVideo': false,
        'isPlaying': true,
        'isReading': false,
        'length': 65000,
        'position': 0,
        'play': 'Play',
        'pause': 'Pause',
        'stop': 'Stop',
      });
      rig.player.stop();
      await tester.pump();
      expect(told.last.method, 'hide');
    });

    testMedia('never learns the name of an encrypted file', (
      tester,
      rig,
    ) async {
      final told = tester.listen(_playing);
      await rig.show(tester, [
        rig.encrypted(
          'secret plan.mp3',
          bytesOf(['ID3', List.filled(600, 0)]),
          mime: 'audio/mpeg',
        ),
      ]);
      await tester.tap(find.byTooltip('Play'));
      await rig.until(tester, () => rig.players.isPlaying);
      await tester.pump();
      expect((told.last.arguments as Map)['title'], 'Audio');
    });

    testMedia('nothing plays during a call, nor by itself after it', (
      tester,
      rig,
    ) async {
      final told = tester.listen(_playing);
      rig.serve('/a.mp3', bytesOf(['ID3', List.filled(600, 0)]));
      await rig.show(tester, [demoMessage('iris', '$files/a.mp3')]);
      await tester.tap(find.byTooltip('Play'));
      await rig.until(
        tester,
        () => find.byTooltip('Pause').evaluate().isNotEmpty,
      );
      rig.player.isBlocked = true;
      await tester.pump();
      expect(told.last.method, 'hide');
      await tester.tap(find.byTooltip('Play'));
      await tester.say(_playing, 'play');
      expect(rig.player.ready!.value.isPlaying, isFalse);
      rig.player.stop();
      await tester.pump();
      await tester.tap(find.byTooltip('Play'));
      await tester.pump();
      expect(rig.player.playable, isNull);
      rig.player.isBlocked = false;
      await tester.pump();
      expect(rig.player.playable, isNull);
      await tester.tap(find.byTooltip('Play'));
      await rig.until(
        tester,
        () => find.byTooltip('Pause').evaluate().isNotEmpty,
      );
    });

    testMedia('hears of a jump, and not of the time that goes by', (
      tester,
      rig,
    ) async {
      final told = tester.listen(_playing);
      await play(tester, rig, 'a.mp3');
      told.clear();
      for (var tenth = 0; tenth < 30; tenth++) {
        rig.players.position += const Duration(milliseconds: 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(told, isEmpty);
      await tester.say(_playing, 'seek', 40000);
      expect(rig.players.position, const Duration(seconds: 40));
      expect((told.last.arguments as Map)['position'], 40000);
    });

    testMedia('has buttons that work', (tester, rig) async {
      final told = tester.listen(_playing);
      await play(tester, rig, 'a.mp3');
      await tester.say(_playing, 'pause');
      expect(rig.players.isPlaying, isFalse);
      expect((told.last.arguments as Map)['isPlaying'], isFalse);
      await tester.say(_playing, 'play');
      expect(rig.players.isPlaying, isTrue);
      await tester.say(_playing, 'stop');
      expect(rig.player.playable, isNull);
    });
  });

  group('when the reader leaves the app', () {
    testMedia('a sound plays on', (tester, rig) async {
      await play(tester, rig, 'a.mp3');
      await tester.goHome();
      expect(rig.players.isPlaying, isTrue);
      await tester.comeBack();
      expect(find.byType(SoundRow), findsOne);
    });

    testMedia('a video pauses without a small window', (tester, rig) async {
      rig.players.size = const Size(640, 360);
      await play(tester, rig, 'a.mp4');
      await tester.goHome();
      expect(rig.players.isPlaying, isFalse);
      await tester.comeBack();
      expect(rig.players.isPlaying, isFalse);
      expect(rig.player.playable, isNotNull);
    });

    testMedia('a video plays in the next window after the first was closed', (
      tester,
      rig,
    ) async {
      rig.players.size = const Size(640, 360);
      await play(tester, rig, 'a.mp4');
      await tester.goHome();
      const <AppLifecycleState>[
        .detached,
        .resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      rig.player.resume();
      await tester.pump();
      expect(rig.players.isPlaying, isTrue);
    });

    testMedia(
      'a video goes on in a small window, and the app waits as it was',
      (tester, rig) async {
        final told = tester.listen(_smallWindow);
        rig.players.size = const Size(640, 360);
        await play(tester, rig, 'a.mp4');
        expect(told.single.method, 'follow');
        expect(told.single.arguments, {'width': 640.0, 'height': 360.0});
        final box = find.byType(VideoBox, skipOffstage: false);
        final size = tester.getSize(box);

        rig.players.read(isReading: true);
        await tester.pump();
        expect(told, hasLength(1));
        expect(find.byTooltip('Pause'), findsOne);

        await tester.say(_smallWindow, 'changed', true);
        tester.view.physicalSize = const Size(160, 90);
        await tester.pump();
        expect(find.byType(VideoBox), findsNothing);
        expect(tester.getSize(box), size);
        expect(tester.getSize(find.byType(VideoPlayer)), const Size(160, 90));
        await tester.goHome();
        expect(rig.players.isPlaying, isTrue);
        await tester.say(_playing, 'pause');
        expect(told, hasLength(1));

        await tester.comeBack();
        await tester.say(_smallWindow, 'changed', false);
        expect(tester.getSize(find.byType(VideoBox)), size);
        tester.view.physicalSize = const Size(800, 360);
        await tester.pump();
        expect(tester.getSize(find.byType(Scaffold)), const Size(800, 360));
        expect(told.last.arguments, isNull);
        expect(tester.takeException(), isNull);
      },
    );

    testMedia('a call goes on in a small window, also when that is closed', (
      tester,
      rig,
    ) async {
      final told = tester.listen(_smallWindow);
      rig.players.size = const Size(640, 360);
      await play(tester, rig, 'a.mp4');
      rig.player.isBlocked = true;
      rig.call.value = (
        id: 'iris',
        picture: (stream: _NoStream(), trackId: 'camera'),
        isScreen: false,
      );
      await tester.pump();
      expect(told.last.arguments, containsPair('track', 'camera'));
      expect(find.text('call'), findsNothing);

      await tester.say(_smallWindow, 'changed', true);
      expect(find.text('call'), findsOne);
      expect(find.byType(VideoPlayer), findsNothing);
      await tester.say(_smallWindow, 'closed');
      expect(rig.player.playable, isNotNull);

      rig.call.value = null;
      await tester.say(_smallWindow, 'changed', false);
      expect(find.text('call'), findsNothing);
      expect(told.last.arguments, isNull);
    });

    testMedia('a small window that is closed stops the video', (
      tester,
      rig,
    ) async {
      rig.players.size = const Size(640, 360);
      await play(tester, rig, 'a.mp4');
      await tester.say(_smallWindow, 'changed', true);
      await tester.say(_smallWindow, 'changed', false);
      await tester.say(_smallWindow, 'closed');
      expect(rig.player.playable, isNull);
    });
  });
}
