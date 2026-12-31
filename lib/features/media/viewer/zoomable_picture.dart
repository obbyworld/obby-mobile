import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/motion.dart';

const _mostZoom = 8.0;
const _doubleTapZoom = 3.0;

/// One picture as large as the screen allows, which two fingers, a double tap
/// or a wheel enlarge.
class ZoomablePicture extends StatefulWidget {
  const new(
    this.url, {
    required this.text,
    required this.gate,
    required this.onTap,
    required this.onRetry,
    required this.onZoom,
    super.key,
  });

  final TrustedUrl url;

  /// What the message calls it.
  final String text;
  final Gate gate;
  final VoidCallback onTap;

  /// Wants to load it again after it failed, with where its address leads when
  /// that is why.
  final ValueChanged<ChatLink?> onRetry;
  final void Function({required bool isZoomed}) onZoom;

  @override
  State<ZoomablePicture> createState() => _ZoomablePictureState();
}

class _ZoomablePictureState extends State<ZoomablePicture>
    with SingleTickerProviderStateMixin {
  final _view = TransformationController();
  late final AnimationController _zooming = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addListener(_onZooming);
  Matrix4Tween? _way;
  Offset _tapped = Offset.zero;
  Size? _screen;

  late final _image = GatedImage(
    widget.url,
    gate: widget.gate,
    longestSide: mostSideAlone,
  );

  @override
  void initState() {
    super.initState();
    _view.addListener(() => widget.onZoom(isZoomed: _isZoomed));
  }

  /// The part that was shown lies somewhere else on a screen of another size.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screen = MediaQuery.sizeOf(context);
    if (_screen != null && screen != _screen) {
      _zooming.stop();
      _view.value = Matrix4.identity();
    }
    _screen = screen;
  }

  @override
  void dispose() {
    _zooming.dispose();
    _view.dispose();
    // It can take as much memory as all the pictures of a chat.
    unawaited(_image.evict());
    super.dispose();
  }

  bool get _isZoomed => _view.value.getMaxScaleOnAxis() > 1.01;

  void _onZooming() => _view.value = _way!.transform(
    Curves.easeOutCubic.transform(_zooming.value),
  );

  void _onDoubleTap() {
    final target = _isZoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(
              _tapped.dx * (1 - _doubleTapZoom),
              _tapped.dy * (1 - _doubleTapZoom),
              0,
              1,
            )
            ..scaleByDouble(_doubleTapZoom, _doubleTapZoom, 1, 1));
    if (reducesMotion(context)) {
      _view.value = target;
      return;
    }
    _way = Matrix4Tween(begin: _view.value, end: target);
    _zooming.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    excludeFromSemantics: true,
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onDoubleTapDown: (details) => _tapped = details.localPosition,
    onDoubleTap: _onDoubleTap,
    child: InteractiveViewer(
      transformationController: _view,
      maxScale: _mostZoom,
      minScale: 1,
      onInteractionStart: (_) => _zooming.stop(),
      child: Semantics(
        image: true,
        label: widget.text,
        child: SizedBox.expand(
          child: Image(
            image: _image,
            fit: BoxFit.scaleDown,
            excludeFromSemantics: true,
            frameBuilder: (context, picture, frame, _) =>
                frame == null ? _buildPreview(context) : picture,
            errorBuilder: (context, error, _) => _buildFailure(context, error),
          ),
        ),
      ),
    ),
  );

  Widget _buildFailure(BuildContext context, Object error) {
    final l10n = L10n.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 12,
      children: [
        Text(whyNoPicture(error, l10n), textAlign: TextAlign.center),
        if (widget.gate.sizeOf(widget.url) == null)
          OutlinedButton(
            onPressed: () =>
                widget.onRetry(error is GateException ? error.movedTo : null),
            child: Text(l10n.chatTryAgain),
          ),
      ],
    );
  }

  /// The small one from the chat, until the large one is decoded.
  Widget _buildPreview(BuildContext context) => Center(
    child: SizedBox.fromSize(
      size: widget.gate.sizeOf(widget.url),
      child: Image(
        image: chatImageOf(
          widget.url,
          widget.gate,
          PictureShape.large,
          density: MediaQuery.devicePixelRatioOf(context),
        ),
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        loadingBuilder: (_, picture, progress) =>
            progress == null ? picture : LoadingPicture(progress),
        errorBuilder: (_, _, _) => const SizedBox.expand(),
      ),
    ),
  );
}
