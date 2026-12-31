import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/features/media/message_media.dart';
import 'package:video_player/video_player.dart';

/// A sound or a video in a message. The same file in two messages is two of
/// them.
@immutable
final class Playable {
  const new(
    this.media, {
    required this.gate,
    required this.server,
    required this.chat,
  });

  final LinkedMedia media;
  final Gate gate;
  final String server;
  final CaseFolded chat;

  bool get isVideo => media.kind == MediaKind.video;

  /// What its address calls the file. It can be empty.
  String get fileName => media.link.fileName;

  (String, CaseFolded, int, int, WebLink) get _id {
    final MessageKey(:timeMs, :seq) = media.message.key;
    return (server, chat, timeMs, seq, media.link);
  }

  @override
  bool operator ==(Object other) => other is Playable && other._id == _id;

  @override
  int get hashCode => _id.hashCode;
}

sealed class PlayState {
  const new();
}

final class PlayLoading extends PlayState {
  new();

  /// How much of the file is here, or null while we do not know.
  final progress = ValueNotifier<double?>(null);
}

final class PlayReady extends PlayState {
  const new(this.video);

  final VideoPlayerController video;
}

final class PlayNotLoaded extends PlayState {
  const new(this.reason);

  final GateException reason;
}

/// The file is here, and this device cannot play it.
final class PlayRefused extends PlayState {
  const new(this.file);

  final GatedFile file;
}

/// Plays one sound or video at a time, whichever chat is open.
///
/// The player of the system never sees an address, only a file that the gate
/// fetched.
final class MediaPlayer extends ChangeNotifier {
  Playable? get playable => _playable;
  Playable? _playable;

  /// Where [playable] is. Without one it means nothing.
  PlayState get state => _state;
  PlayState _state = PlayLoading();

  /// Whether the message of [playable] is on the screen, with its own controls.
  final ValueNotifier<bool> isInSight = ValueNotifier(false);

  /// Whether something else needs the quiet, such as a call. What plays then
  /// waits until the reader starts it again.
  bool get isBlocked => _isBlocked;
  bool _isBlocked = false;
  set isBlocked(bool isBlocked) {
    if (isBlocked == _isBlocked) return;
    _isBlocked = isBlocked;
    if (isBlocked) quiet();
    notifyListeners();
  }

  /// Ends what the reader would hear now.
  void quiet() => state is PlayLoading ? stop() : pause();

  PlayState? stateOf(Playable playable) =>
      playable == _playable ? _state : null;

  /// Plays [playable] from its start, in place of what plays now.
  Future<void> play(Playable playable) async {
    if (isBlocked) return;
    stop();
    _playable = playable;
    // The reader tapped it, so it is there.
    isInSight.value = true;
    final loading = PlayLoading();
    _become(loading);
    final Playable(:gate, :media, :isVideo) = playable;
    final url = media.allowed.url;
    gate.askAgain(url);
    final GatedFile file;
    try {
      file = await gate.fetch(
        url,
        onProgress: (received, total) {
          if (total != null) loading.progress.value = received / total;
        },
      );
    } on GateException catch (failure) {
      if (_state == loading) _become(PlayNotLoaded(failure));
      return;
    }
    if (_state != loading) return;
    if (!const {MediaKind.audio, MediaKind.video}.contains(file.format.kind)) {
      return _become(PlayRefused(file));
    }
    final video = VideoPlayerController.file(
      file.file,
      videoPlayerOptions: VideoPlayerOptions(
        allowBackgroundPlayback: true,
        preventsDisplaySleepDuringVideoPlayback: isVideo,
      ),
    );
    final ready = PlayReady(video);
    // It counts from here on, so that it goes when the reader stops it.
    _video = video;
    try {
      await video.initialize();
    } on PlatformException {
      if (_video == video) _refuse(file);
      return;
    }
    if (_video != video) return;
    if (video.value.duration <= _noLength) {
      video.value = video.value.copyWith(duration: endless);
    }
    video.addListener(() {
      if (_video != video) return;
      if (video.value.hasError) {
        _refuse(file);
      } else if (video.value.isCompleted) {
        stop();
      } else {
        _playWhileReading(video);
      }
    });
    _become(ready);
    resume();
  }

  VideoPlayerController? _video;

  /// The player of [playable], once it can play.
  VideoPlayerController? get ready => switch (_state) {
    PlayReady(:final video) when video == _video => video,
    _ => null,
  };

  /// Android's player gives a length below zero to a file that does not say it,
  /// which arrives here as this.
  static const _noLength = Duration(milliseconds: 1);

  /// The length of such a file. The player takes a position behind the length
  /// for the end.
  static const endless = Duration(days: 1);

  bool _shouldPlay = false;
  bool _isReading = false;

  /// While the player reads more of the file it says that it does not play. It
  /// goes on by itself, so for the reader it plays.
  void _playWhileReading(VideoPlayerController video) {
    final isReading = video.value.isBuffering && _shouldPlay;
    if (!isReading && !_isReading) return;
    _isReading = isReading;
    video.value = video.value.copyWith(isPlaying: isReading);
  }

  void pause() {
    _shouldPlay = false;
    unawaited(_video?.pause());
  }

  void resume() {
    if (isBlocked) return;
    _shouldPlay = true;
    unawaited(_video?.play());
  }

  void seek(Duration position) => unawaited(_video?.seekTo(position));

  void stop() {
    if (_playable case Playable(:final gate, :final media)
        when _state is PlayLoading) {
      gate.cancel(media.allowed.url);
    }
    _playable = null;
    _close();
    notifyListeners();
  }

  /// Stops what [server] plays, or only its [chat], or the message with this
  /// [msgid] there.
  void leave(String server, {CaseFolded? chat, String? msgid}) {
    if (_playable case final playable?
        when playable.server == server &&
            (chat == null || playable.chat == chat) &&
            (msgid == null || playable.media.message.msgid == msgid)) {
      stop();
    }
  }

  void _refuse(GatedFile file) {
    _close();
    _become(PlayRefused(file));
  }

  void _close() {
    unawaited(_video?.dispose());
    _video = null;
  }

  void _become(PlayState state) {
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _close();
    isInSight.dispose();
    super.dispose();
  }
}
