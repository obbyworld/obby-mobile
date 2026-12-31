import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/engine/calls/spotlight.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:video_player/video_player.dart';

/// Lets a call or a video go on in a small window over other apps when the
/// reader leaves ours, and pauses a video where there is none.
class SmallWindow extends StatefulWidget {
  const new(
    this.player, {
    required this.call,
    required this.callBuilder,
    required this.child,
    super.key,
  });

  final MediaPlayer player;

  /// What a call has to show.
  final ValueListenable<Spotlight?> call;
  final Widget Function(Spotlight call) callBuilder;
  final Widget child;

  @override
  State<SmallWindow> createState() => _SmallWindowState();
}

class _SmallWindowState extends State<SmallWindow> {
  static const _channel = OptionalMethodChannel(
    'world.obby.mobile/small_window',
  );

  /// iOS may open the small window only after it sent us to the background.
  static final _timeToOpen = Duration(
    seconds: defaultTargetPlatform == TargetPlatform.iOS ? 1 : 0,
  );

  /// The window keeps it while the people in it change.
  static const _callShape = Size(3, 4);

  late final AppLifecycleListener _lifecycle;
  Timer? _leaving;
  VideoPlayerController? _video;
  Map<String, Object>? _followed;
  bool _isAway = false;
  bool _isSmall = false;

  /// What the window was like before it got small.
  late MediaQueryData _large;
  Size? _smallSize;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_answer);
    widget.player.addListener(_follow);
    widget.call.addListener(_onCall);
    _lifecycle = AppLifecycleListener(
      onPause: () => _leaving = Timer(_timeToOpen, () {
        _isAway = true;
        _update();
      }),
      onRestart: _comeBack,
      // Android opens a new window for a closed one without a restart.
      onResume: _comeBack,
    );
    _follow();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    widget.player.removeListener(_follow);
    widget.call.removeListener(_onCall);
    _video?.removeListener(_update);
    _lifecycle.dispose();
    _leaving?.cancel();
    super.dispose();
  }

  void _comeBack() {
    _leaving?.cancel();
    _isAway = false;
  }

  Future<void> _answer(MethodCall call) async {
    switch (call.method) {
      case 'changed':
        setState(() => _isSmall = call.arguments as bool);
        _update();
      case 'closed':
        // A call goes on without a picture.
        if (widget.call.value == null) widget.player.stop();
      case final unknown:
        throw MissingPluginException(unknown);
    }
  }

  void _follow() {
    _video?.removeListener(_update);
    _video = widget.player.ready?..addListener(_update);
    _update();
  }

  void _onCall() => setState(_update);

  void _update() {
    final value = _video?.value;
    final hasPicture = value != null && !value.size.isEmpty;
    // One that is paused stays in the small window, where it can go on.
    final shown = switch (widget.call.value) {
      final call? => {
        'track': call.picture.trackId,
        'width': _callShape.width,
        'height': _callShape.height,
      },
      null when hasPicture && (value.isPlaying || _isSmall) => {
        'width': value.size.width,
        'height': value.size.height,
      },
      null => null,
    };
    if (!mapEquals(shown, _followed)) {
      _followed = shown;
      unawaited(_channel.invokeMethod('follow', shown));
    }
    if (hasPicture && value.isPlaying && _isAway && !_isSmall) {
      widget.player.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = MediaQuery.of(context);
    // On Android the whole app becomes the small window. We keep the size it
    // had, so that every list is where the reader left it afterwards.
    final isSmall = _isSmall && defaultTargetPlatform == TargetPlatform.android;
    final isFrozen = isSmall || now.size == _smallSize;
    if (!isFrozen) {
      _large = now;
      _smallSize = null;
    } else if (now.size != _large.size) {
      _smallSize = now.size;
    }
    final Size(:width, :height) = _large.size;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: isSmall,
          child: TickerMode(
            enabled: !isSmall,
            child: MediaQuery(
              data: _large,
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: isFrozen ? width : null,
                maxWidth: isFrozen ? width : null,
                minHeight: isFrozen ? height : null,
                maxHeight: isFrozen ? height : null,
                child: widget.child,
              ),
            ),
          ),
        ),
        if (widget.call.value case final call? when isSmall)
          ColoredBox(
            color: const Color(0xFF000000),
            child: widget.callBuilder(call),
          )
        else if (_video case final video? when isSmall)
          ColoredBox(
            color: const Color(0xFF000000),
            child: Center(
              child: AspectRatio(
                aspectRatio: video.value.aspectRatio,
                child: VideoPlayer(video),
              ),
            ),
          ),
      ],
    );
  }
}
