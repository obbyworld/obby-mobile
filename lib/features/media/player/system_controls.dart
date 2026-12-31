import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/player_controls.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:video_player/video_player.dart';

/// Shows what plays on the lock screen and among the controls of the system,
/// which also let a sound play on while no window is open.
///
/// It tells the system the name of the file, and neither the chat nor the
/// server.
class SystemControls extends StatefulWidget {
  const new(this.player, {required this.child, super.key});

  final MediaPlayer player;
  final Widget child;

  @override
  State<SystemControls> createState() => _SystemControlsState();
}

class _SystemControlsState extends State<SystemControls> {
  static const _channel = OptionalMethodChannel('world.obby.mobile/playing');

  /// The system moves the time on by itself, so it only has to hear about more
  /// than this.
  static const _jump = Duration(seconds: 1);

  VideoPlayerController? _video;
  Map<String, Object?>? _told;
  Duration _position = Duration.zero;

  MediaPlayer get _player => widget.player;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_answer);
    _player.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _player.removeListener(_follow);
    _video?.removeListener(_tell);
    super.dispose();
  }

  Future<void> _answer(MethodCall call) async => switch (call.method) {
    'play' => _player.resume(),
    'pause' => _player.pause(),
    'stop' => _player.stop(),
    'seek' => _player.seek(Duration(milliseconds: call.arguments as int)),
    final unknown => throw MissingPluginException(unknown),
  };

  void _follow() {
    _video?.removeListener(_tell);
    _video = _player.ready?..addListener(_tell);
    _tell();
  }

  void _tell() {
    final value = _video?.value;
    if (value == null || _player.isBlocked) {
      if (_told != null) unawaited(_channel.invokeMethod('hide'));
      _told = null;
      return;
    }
    final l10n = L10n.of(context);
    final isVideo = !value.size.isEmpty;
    final playable = _player.playable!;
    final kind = isVideo ? l10n.mediaVideo : l10n.mediaSound;
    final playing = {
      // Everybody can read the lock screen.
      'title': playable.media.file == null
          ? playableTitle(playable, l10n)
          : kind,
      'kind': kind,
      'isVideo': isVideo,
      'isPlaying': value.isPlaying,
      'isReading': value.isBuffering,
      'length': value.duration == MediaPlayer.endless
          ? null
          : value.duration.inMilliseconds,
      'play': l10n.mediaPlay,
      'pause': l10n.mediaPause,
      'stop': l10n.mediaStop,
    };
    final hasJumped = (value.position - _position).abs() > _jump;
    _position = value.position;
    if (!hasJumped && mapEquals(playing, _told)) return;
    _told = playing;
    unawaited(
      _channel.invokeMethod('show', {
        ...playing,
        'position': _position.inMilliseconds,
      }),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
