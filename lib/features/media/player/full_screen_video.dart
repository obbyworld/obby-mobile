import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/video_stage.dart';
import 'package:obby_mobile/features/media/viewer/media_actions.dart';
import 'package:obby_mobile/features/media/viewer/picture_viewer.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Shows the video that plays over the whole screen, until it ends.
Future<void> showFullScreenVideo(BuildContext context, MediaPlayer player) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: viewerRoute),
        fullscreenDialog: true,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (_, _, _) => FullScreenVideo(player),
      ),
    );

class FullScreenVideo extends StatefulWidget {
  const new(this.player, {super.key});

  final MediaPlayer player;

  @override
  State<FullScreenVideo> createState() => _FullScreenVideoState();
}

class _FullScreenVideoState extends State<FullScreenVideo> {
  late final Playable _playable = widget.player.playable!;
  late final PlayState _state = widget.player.state;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_leaveWhenOver);
  }

  @override
  void dispose() {
    widget.player.removeListener(_leaveWhenOver);
    super.dispose();
  }

  void _leaveWhenOver() {
    if (widget.player.stateOf(_playable) == _state) return;
    final route = ModalRoute.of(context)!;
    if (route.isActive) Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    void leave() => Navigator.pop(context);
    final Playable(:media, :gate, :fileName) = _playable;
    return Theme(
      data: obbyTheme(Brightness.dark),
      child: AnnotatedRegion(
        value: SystemUiOverlayStyle.light,
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): leave},
          child: Focus(
            autofocus: true,
            child: ScaffoldMessenger(
              child: Scaffold(
                backgroundColor: Colors.black,
                extendBody: true,
                // What we say about a button appears above the controls.
                bottomNavigationBar: const SafeArea(
                  child: SizedBox(height: kMinInteractiveDimension),
                ),
                body: MediaQuery(
                  data: MediaQuery.of(context),
                  child: switch (_state) {
                    PlayReady(:final video) => VideoStage(
                      video,
                      player: widget.player,
                      top: Row(
                        children: [
                          IconButton(
                            tooltip: l10n.mediaClose,
                            icon: const Icon(Icons.close_rounded),
                            onPressed: leave,
                          ),
                          const Spacer(),
                          MediaActions(
                            media.allowed.url,
                            name: fileName,
                            gate: gate,
                            isPicture: false,
                          ),
                        ],
                      ),
                      button: IconButton(
                        tooltip: l10n.mediaExitFullScreen,
                        icon: const Icon(Icons.fullscreen_exit_rounded),
                        onPressed: leave,
                      ),
                    ),
                    _ => const SizedBox.expand(),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
