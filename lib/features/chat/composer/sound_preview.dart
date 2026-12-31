import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/clock_text.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

/// Lets the reader hear a sound before it goes out. Next to the button it shows
/// [title], or how far it is.
class SoundPreview extends StatefulWidget {
  const new(
    this.file, {
    required this.title,
    required this.side,
    required this.onSound,
    super.key,
  });

  final File file;
  final Widget title;
  final double side;

  /// Nothing else may play then.
  final VoidCallback onSound;

  @override
  State<SoundPreview> createState() => _SoundPreviewState();
}

class _SoundPreviewState extends State<SoundPreview> {
  late final Calls _calls = context.read();
  VideoPlayerController? _player;
  bool _canPlay = true;

  @override
  void initState() {
    super.initState();
    _calls.current.addListener(_onCall);
  }

  @override
  void dispose() {
    _calls.current.removeListener(_onCall);
    unawaited(_player?.dispose());
    _player = null;
    super.dispose();
  }

  void _onCall() {
    if (_calls.current.value != null) _stop();
  }

  Future<void> _play() async {
    if (_calls.running != null) return;
    widget.onSound();
    final player = _player = VideoPlayerController.file(widget.file);
    player.addListener(() {
      if (_player != player) return;
      if (player.value.hasError) _canPlay = false;
      if (player.value.isCompleted || !_canPlay) return _stop();
      setState(() {});
    });
    try {
      await player.initialize();
      if (_player == player) await player.play();
    } on PlatformException {
      if (_player != player) return;
      _canPlay = false;
      _stop();
    }
  }

  void _stop() {
    unawaited(_player?.dispose());
    setState(() => _player = null);
  }

  @override
  Widget build(BuildContext context) {
    final texts = L10n.of(context);
    return Row(
      children: [
        SizedBox.square(
          dimension: widget.side,
          child: _canPlay
              ? IconButton(
                  tooltip: _player == null ? texts.mediaPlay : texts.mediaStop,
                  color: ObbyColors.of(context).accent,
                  icon: Icon(
                    _player == null
                        ? Icons.play_arrow_rounded
                        : Icons.stop_rounded,
                  ),
                  onPressed: () =>
                      _player == null ? unawaited(_play()) : _stop(),
                )
              : Icon(
                  Icons.graphic_eq_rounded,
                  color: ObbyColors.of(context).muted,
                ),
        ),
        switch (_player) {
          final player? => Text(
            clockText(player.value.position),
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          null => widget.title,
        },
      ],
    );
  }
}
