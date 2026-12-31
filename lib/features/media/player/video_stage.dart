import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/player_controls.dart';
import 'package:obby_mobile/ui/theme/motion.dart';
import 'package:video_player/video_player.dart';

/// A video that plays, with its controls over the lower edge. They go while
/// nobody touches it, and a tap brings them back.
class VideoStage extends StatefulWidget {
  const new(
    this.video, {
    required this.player,
    required this.button,
    this.top,
    super.key,
  });

  final VideoPlayerController video;
  final MediaPlayer player;

  /// At the end of the controls.
  final Widget button;

  /// Over the upper edge of a video that fills the screen.
  final Widget? top;

  @override
  State<VideoStage> createState() => _VideoStageState();
}

class _VideoStageState extends State<VideoStage> {
  bool _isShown = true;
  Timer? _hiding;

  @override
  void initState() {
    super.initState();
    _hideLater();
  }

  @override
  void dispose() {
    _hiding?.cancel();
    super.dispose();
  }

  void _hideLater() {
    _hiding?.cancel();
    _hiding = Timer(
      const Duration(seconds: 3),
      () => setState(() => _isShown = false),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.video,
    builder: (context, value, picture) {
      final isShown =
          _isShown ||
          !value.isPlaying ||
          value.size.isEmpty ||
          MediaQuery.accessibleNavigationOf(context);
      return Listener(
        onPointerDown: (_) => _hideLater(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => setState(() => _isShown = !isShown),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (value.size.isEmpty)
                const Icon(Icons.graphic_eq_rounded, size: 48)
              else
                Center(
                  child: AspectRatio(
                    aspectRatio: value.aspectRatio,
                    child: picture,
                  ),
                ),
              IgnorePointer(
                ignoring: !isShown,
                child: AnimatedOpacity(
                  opacity: isShown ? 1 : 0,
                  duration: Duration(
                    milliseconds: reducesMotion(context) ? 0 : 150,
                  ),
                  child: _buildControls(),
                ),
              ),
            ],
          ),
        ),
      );
    },
    child: VideoPlayer(widget.video),
  );

  Widget _buildControls() {
    final top = widget.top;
    final isOnScreenEdge = top != null;
    return Column(
      children: [
        if (top != null)
          ColoredBox(
            color: Colors.black54,
            child: SafeArea(bottom: false, child: top),
          ),
        const Spacer(),
        ColoredBox(
          color: Colors.black54,
          child: SafeArea(
            top: false,
            left: isOnScreenEdge,
            right: isOnScreenEdge,
            bottom: isOnScreenEdge,
            minimum: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                PlayButton(
                  PlayReady(widget.video),
                  player: widget.player,
                  onPlay: widget.player.resume,
                ),
                Expanded(child: SeekBar(widget.video)),
                PlayTime(widget.video),
                widget.button,
              ],
            ),
          ),
        ),
      ],
    );
  }
}
