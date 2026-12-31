import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';

/// Tells [player] whether [child] can be seen, which holds the controls of
/// [playable].
class PlayerSight extends StatefulWidget {
  const new(
    this.playable, {
    required this.player,
    required this.child,
    super.key,
  });

  final Playable playable;
  final MediaPlayer player;
  final Widget child;

  @override
  State<PlayerSight> createState() => _PlayerSightState();
}

class _PlayerSightState extends State<PlayerSight> {
  /// A message that is drawn anew has two of these for a moment, and only the
  /// newer one counts.
  static _PlayerSightState? _newest;

  ScrollPosition? _scroll;
  bool _isLooking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll?.removeListener(_lookAfterFrame);
    _scroll = Scrollable.maybeOf(context)?.position
      ?..addListener(_lookAfterFrame);
  }

  @override
  void dispose() {
    _scroll?.removeListener(_lookAfterFrame);
    _lookAfterFrame();
    super.dispose();
  }

  void _lookAfterFrame() {
    if (_isLooking) return;
    _isLooking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isLooking = false;
      final PlayerSight(:playable, :player) = widget;
      if (mounted) _newest = this;
      if (_newest != this || player.playable != playable) return;
      player.isInSight.value = mounted && _isOnScreen();
      if (!mounted) _newest = null;
    });
  }

  bool _isOnScreen() {
    final box = context.findRenderObject()! as RenderBox;
    final viewport = RenderAbstractViewport.maybeOf(box) as RenderBox?;
    if (viewport == null) return true;
    final middle = box.localToGlobal(
      box.size.center(Offset.zero),
      ancestor: viewport,
    );
    return viewport.size.contains(middle);
  }

  @override
  Widget build(BuildContext context) {
    _lookAfterFrame();
    return widget.child;
  }
}
