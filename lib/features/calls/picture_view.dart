import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';

/// Draws what a camera or a screen sends, and [waiting] until the first of it
/// is there. Give it the picture as its key, since it never changes to another.
class PictureView extends StatefulWidget {
  const new(
    this.picture, {
    required this.waiting,
    this.isWhole = false,
    this.isMirrored = false,
    super.key,
  });

  final Picture picture;
  final Widget waiting;

  /// Shows all of it, with bars beside it, where it would else be cut.
  final bool isWhole;
  final bool isMirrored;

  @override
  State<PictureView> createState() => _PictureViewState();
}

class _PictureViewState extends State<PictureView> {
  final _renderer = RTCVideoRenderer();
  late final Future<void> _started;
  bool _hasPicture = false;

  @override
  void initState() {
    super.initState();
    _renderer.onFirstFrameRendered = () {
      if (mounted) setState(() => _hasPicture = true);
    };
    _started = _start();
  }

  Future<void> _start() async {
    try {
      await _renderer.initialize();
      if (!mounted) return;
      final (:stream, :trackId) = widget.picture;
      await _renderer.setSrcObject(stream: stream, trackId: trackId);
      if (mounted) setState(() {});
    } on Object catch (error) {
      // The person may have left by now.
      if (!isMediaFailure(error)) rethrow;
    }
  }

  @override
  void dispose() {
    unawaited(_started.whenComplete(_renderer.dispose));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (_renderer.textureId != null)
        RTCVideoView(
          _renderer,
          mirror: widget.isMirrored,
          objectFit: widget.isWhole
              ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
              : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
      if (!_hasPicture) widget.waiting,
    ],
  );
}
