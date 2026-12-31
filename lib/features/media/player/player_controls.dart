import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:video_player/video_player.dart';

/// What we call [playable] where the reader sees it.
String playableTitle(Playable playable, L10n l10n) {
  final Playable(:media, :isVideo, :fileName) = playable;
  if (!isVideo && media.link.isVoiceMessage) return l10n.mediaVoiceMessage;
  if (fileName.isNotEmpty) return shownName(fileName);
  return isVideo ? l10n.mediaVideo : l10n.mediaSound;
}

/// The one button of a sound or video, which starts it, pauses it, or stops it
/// while it loads. [state] is null while something else plays.
class PlayButton extends StatelessWidget {
  const new(
    this.state, {
    required this.player,
    required this.onPlay,
    this.isLarge = false,
    super.key,
  });

  final PlayState? state;
  final MediaPlayer player;
  final VoidCallback onPlay;

  /// Whether it stands alone in the middle of a video.
  final bool isLarge;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final (play, resume) = player.isBlocked
        ? (null, null)
        : (onPlay, player.resume);
    return switch (state) {
      PlayReady(:final video) => ValueListenableBuilder(
        valueListenable: video,
        builder: (context, value, _) => IconButton(
          tooltip: value.isPlaying ? l10n.mediaPause : l10n.mediaPlay,
          icon: Icon(
            value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          ),
          onPressed: value.isPlaying ? player.pause : resume,
        ),
      ),
      PlayLoading(:final progress) => Stack(
        alignment: Alignment.center,
        children: [
          LoadingRing(progress, dimension: isLarge ? 56 : 36),
          IconButton(
            tooltip: l10n.mediaStop,
            icon: const Icon(Icons.stop_rounded),
            onPressed: player.stop,
          ),
        ],
      ),
      PlayNotLoaded() ||
      PlayRefused() ||
      null when isLarge => IconButton.filled(
        tooltip: l10n.mediaPlay,
        icon: const Icon(Icons.play_arrow_rounded),
        iconSize: 32,
        style: IconButton.styleFrom(fixedSize: const Size.square(56)),
        onPressed: play,
      ),
      PlayNotLoaded() || PlayRefused() || null => IconButton(
        tooltip: l10n.mediaPlay,
        icon: const Icon(Icons.play_arrow_rounded),
        onPressed: play,
      ),
    };
  }
}

/// How much of a file is here.
class LoadingRing extends StatelessWidget {
  const new(this.progress, {this.dimension = 36, super.key});

  final ValueNotifier<double?> progress;
  final double dimension;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: dimension,
    child: ValueListenableBuilder(
      valueListenable: progress,
      builder: (context, value, _) => CircularProgressIndicator(
        value: value,
        strokeWidth: 3,
        semanticsLabel: L10n.of(context).timelineLoading,
      ),
    ),
  );
}

/// Where [video] is, and how long it is when its file says so.
class PlayTime extends StatelessWidget {
  const new(this.video, {super.key});

  final VideoPlayerController video;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: video,
    builder: (context, value, _) {
      final VideoPlayerValue(:position, :duration) = value;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 112),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            duration == MediaPlayer.endless
                ? _clock(position)
                : '${_clock(position)} / ${_clock(duration)}',
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      );
    },
  );
}

String _clock(Duration time) {
  String two(int number) => '$number'.padLeft(2, '0');
  final minutes = time.inMinutes.remainder(60);
  final seconds = two(time.inSeconds.remainder(60));
  return time.inHours > 0
      ? '${time.inHours}:${two(minutes)}:$seconds'
      : '$minutes:$seconds';
}

/// Moves [video] to another time. Without a known length there is none.
class SeekBar extends StatefulWidget {
  const new(this.video, {super.key});

  final VideoPlayerController video;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  /// Where the finger is, which counts for more than where the video is.
  double? _held;

  Future<void> _seek(double milliseconds) async {
    await widget.video.seekTo(Duration(milliseconds: milliseconds.round()));
    if (mounted) setState(() => _held = null);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.video,
    builder: (context, value, _) {
      final VideoPlayerValue(:position, :duration) = value;
      if (duration == MediaPlayer.endless) return const SizedBox(height: 48);
      final length = duration.inMilliseconds.toDouble();
      return SidewaysGesture(
        child: Semantics(
          label: L10n.of(context).mediaSeek,
          child: SliderTheme(
            data: const SliderThemeData(
              trackHeight: 3,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
              // This is also how high a finger can hit it.
              overlayShape: RoundSliderOverlayShape(),
              padding: EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Slider(
              max: length,
              value: (_held ?? position.inMilliseconds.toDouble()).clamp(
                0,
                length,
              ),
              semanticFormatterCallback: (value) =>
                  _clock(Duration(milliseconds: value.round())),
              onChanged: (value) => setState(() => _held = value),
              onChangeEnd: (value) => unawaited(_seek(value)),
            ),
          ),
        ),
      );
    },
  );
}
