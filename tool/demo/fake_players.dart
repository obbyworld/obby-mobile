import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Stands in for the players of the system. Time only passes when a test moves
/// [position].
final class FakePlayers extends VideoPlayerPlatform {
  /// What was opened, in order.
  final opened = <Uri>[];

  /// Empty for a sound.
  Size size = Size.zero;
  Duration length = const Duration(seconds: 65);
  bool canPlay = true;

  Duration position = Duration.zero;
  bool isPlaying = false;
  final _events = <int, StreamController<VideoEvent>>{};

  /// How many players were opened and not closed.
  int get alive => _events.length;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final player = opened.length;
    opened.add(Uri.parse(options.dataSource.uri!));
    position = Duration.zero;
    final events = _events[player] = StreamController();
    if (canPlay) {
      events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: length,
          size: size,
        ),
      );
    } else {
      events.addError(PlatformException(code: 'VideoError', message: 'no'));
    }
    return player;
  }

  /// The last one that was opened plays to its end.
  void end() =>
      _events.values.last.add(VideoEvent(eventType: VideoEventType.completed));

  /// The last one that was opened comes to a part it cannot read.
  void fail() => _events.values.last.addError(
    PlatformException(code: 'VideoError', message: 'no'),
  );

  /// The last one that was opened has to read before it goes on, or has read.
  void read({required bool isReading}) => [
    VideoEvent(
      eventType: isReading
          ? VideoEventType.bufferingStart
          : VideoEventType.bufferingEnd,
    ),
    VideoEvent(
      eventType: VideoEventType.isPlayingStateUpdate,
      isPlaying: !isReading && isPlaying,
    ),
  ].forEach(_events.values.last.add);

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    isPlaying = false;
    unawaited(_events.remove(playerId)?.close());
  }

  @override
  Future<void> play(int playerId) async => isPlaying = true;

  @override
  Future<void> pause(int playerId) async => isPlaying = false;

  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      this.position = position;

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF2E5E8C), Color(0xFFD9A066)],
      ),
    ),
    child: SizedBox.expand(),
  );
}
