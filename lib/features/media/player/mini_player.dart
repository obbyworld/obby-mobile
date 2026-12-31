import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/media/player/full_screen_video.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/player_controls.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:video_player/video_player.dart';

/// What plays while its message is out of sight, in one row above a chat.
class MiniPlayer extends StatelessWidget {
  const new(
    this.player, {
    required this.onShow,
    this.isBesideMessage = true,
    super.key,
  });

  final MediaPlayer player;

  /// Goes to the message.
  final ValueChanged<Playable> onShow;

  /// Whether the message can be on the screen together with this.
  final bool isBesideMessage;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([player, player.isInSight]),
    builder: (context, _) => switch (player.playable) {
      final playable? when !(isBesideMessage && player.isInSight.value) =>
        _build(context, playable),
      _ => const SizedBox.shrink(),
    },
  );

  Widget _build(BuildContext context, Playable playable) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    final state = player.state;
    final name = shownName(playable.fileName);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Material(
        color: colors.raised,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            switch (state) {
              PlayNotLoaded() || PlayRefused() => SizedBox.square(
                dimension: 48,
                child: Icon(Icons.error_outline_rounded, color: colors.danger),
              ),
              PlayLoading(:final progress) => SizedBox.square(
                dimension: 48,
                child: Center(child: LoadingRing(progress)),
              ),
              PlayReady() => PlayButton(
                state,
                player: player,
                onPlay: player.resume,
              ),
            },
            if (state case PlayReady(:final video)
                when !video.value.size.isEmpty)
              _SmallVideo(
                video,
                onOpen: () => unawaited(showFullScreenVideo(context, player)),
              ),
            Expanded(
              child: InkWell(
                onTap: () => onShow(playable),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Align(
                    heightFactor: 1,
                    alignment: AlignmentDirectional.centerStart,
                    child: Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              switch (state) {
                                PlayNotLoaded() => l10n.mediaFileNotLoaded,
                                PlayRefused() => l10n.mediaCannotPlay,
                                _ when name.isNotEmpty => name,
                                _ when playable.isVideo => l10n.mediaVideo,
                                _ => l10n.mediaSound,
                              },
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ),
                        if (state case PlayReady(:final video)) PlayTime(video),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.mediaStop,
              icon: const Icon(Icons.close_rounded, size: 20),
              color: colors.muted,
              onPressed: player.stop,
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallVideo extends StatelessWidget {
  const new(this.video, {required this.onOpen});

  final VideoPlayerController video;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: L10n.of(context).mediaFullScreen,
    child: SizedBox(
      width: 80,
      height: 48,
      child: Material(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: video.value.aspectRatio,
                child: VideoPlayer(video),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onOpen),
            ),
          ],
        ),
      ),
    ),
  );
}
