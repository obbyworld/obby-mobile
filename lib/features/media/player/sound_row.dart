import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/play_problem.dart';
import 'package:obby_mobile/features/media/player/player_controls.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// A sound in a message. It loads when the reader plays it.
class SoundRow extends StatelessWidget {
  const new(
    this.playable,
    this.state, {
    required this.player,
    required this.again,
    super.key,
  });

  final Playable playable;
  final PlayState? state;
  final MediaPlayer player;
  final PlayAgain again;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final name = shownName(playable.fileName);
    final title = Text(
      name.isEmpty ? l10n.mediaSound : name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: text.bodyMedium,
    );
    // Two lines fit, also when it shows one, so that nothing moves.
    final height = max<double>(76, MediaQuery.textScalerOf(context).scale(46));
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height, maxWidth: 320),
      child: Material(
        color: colors.pane,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        child: switch (state) {
          final PlayNotLoaded problem => PlayProblem(problem, playable, again),
          final PlayRefused problem => PlayProblem(problem, playable, again),
          final PlayLoading? _ || final PlayReady _ => Row(
            children: [
              const SizedBox(width: 8),
              PlayButton(state, player: player, onPlay: again.play),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: switch (state) {
                    PlayReady(:final video) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                          child: Row(
                            spacing: 8,
                            children: [
                              Expanded(child: title),
                              PlayTime(video),
                            ],
                          ),
                        ),
                        SeekBar(video),
                      ],
                    ),
                    _ => Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          if (name.isNotEmpty)
                            Text(
                              l10n.mediaSound,
                              style: text.bodySmall!.copyWith(
                                color: colors.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  },
                ),
              ),
            ],
          ),
        },
      ),
    );
  }
}
