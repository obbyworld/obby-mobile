import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/play_problem.dart';
import 'package:obby_mobile/features/media/player/player_controls.dart';
import 'package:obby_mobile/features/media/player/video_stage.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// A video in a message. It loads when the reader plays it, and its box stays
/// the same whatever is in there.
class VideoBox extends StatelessWidget {
  const new(
    this.playable,
    this.state, {
    required this.player,
    required this.again,
    required this.onFullScreen,
    super.key,
  });

  static const _size = Size(320, 180);

  final Playable playable;
  final PlayState? state;
  final MediaPlayer player;
  final PlayAgain again;
  final VoidCallback onFullScreen;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: _size.width,
        minHeight: _size.height,
      ),
      child: Material(
        color: state is PlayReady ? Colors.black : colors.pane,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        clipBehavior: Clip.antiAlias,
        child: switch (state) {
          PlayReady(:final video) => SizedBox.fromSize(
            size: _size,
            child: Theme(
              data: obbyTheme(Brightness.dark),
              child: VideoStage(
                video,
                player: player,
                button: IconButton(
                  tooltip: l10n.mediaFullScreen,
                  icon: const Icon(Icons.fullscreen_rounded),
                  onPressed: onFullScreen,
                ),
              ),
            ),
          ),
          final PlayNotLoaded problem => PlayProblem(problem, playable, again),
          final PlayRefused problem => PlayProblem(problem, playable, again),
          final PlayLoading? _ => SizedBox.fromSize(
            size: _size,
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: PlayButton(
                      state,
                      player: player,
                      onPlay: again.play,
                      isLarge: true,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Text(
                    playableTitle(playable, l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall!
                        .copyWith(color: colors.muted),
                  ),
                ),
              ],
            ),
          ),
        },
      ),
    );
  }
}
