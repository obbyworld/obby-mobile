import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/panes/pane_drag_recognizer.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/motion.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const _far = 80.0;
const _enough = 50.0;

/// Pulls a message aside to reply to it. The way that opens the list of chats
/// stays with the panes.
class SwipeToReply extends StatefulWidget {
  const new({required this.onReply, required this.child, super.key});

  final VoidCallback onReply;
  final Widget child;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  late final _pulled = AnimationController(vsync: this, upperBound: _far);
  PaneDragRecognizer? _drag;
  double _finger = 0;
  double _startedAt = 0;

  @override
  void dispose() {
    _pulled.dispose();
    super.dispose();
  }

  void _pull(double distance) {
    final wasEnough = _pulled.value >= _enough;
    _pulled.value = _finger += distance;
    if (!wasEnough && _pulled.value >= _enough) {
      unawaited(HapticFeedback.lightImpact());
    }
  }

  void _letGo() {
    _finger = 0;
    _pulled.animateTo(
      0,
      duration: reducesMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sign = Directionality.of(context) == TextDirection.ltr ? -1 : 1;
    final panes = PaneScope.maybeOf(context)?.controller;
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        PaneDragRecognizer:
            GestureRecognizerFactoryWithHandlers<PaneDragRecognizer>(
              PaneDragRecognizer.new,
              (recognizer) => _drag = recognizer
                ..mayStart = ((event) =>
                    !(panes?.isClaimed(event.pointer) ?? false))
                ..catchesMovingPane = (() => false)
                ..onInterrupted = _letGo
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..onStart = ((_) => _pull(recognizer.headStart * sign))
                ..onUpdate = ((details) => _pull(details.delta.dx * sign))
                ..onEnd = (_) {
                  if (_finger >= _enough) widget.onReply();
                  _letGo();
                },
            ),
      },
      child: Listener(
        onPointerDown: (event) => _startedAt = event.position.dx,
        onPointerMove: (event) {
          final isTowardsReply = (event.position.dx - _startedAt) * sign > 0;
          if (isTowardsReply) _drag?.preview(event);
        },
        child: AnimatedBuilder(
          animation: _pulled,
          child: widget.child,
          builder: (context, child) {
            final pulled = _pulled.value;
            return Stack(
              children: [
                Transform.translate(
                  offset: Offset(pulled * sign, 0),
                  child: child,
                ),
                if (pulled > 0)
                  PositionedDirectional(
                    end: 16,
                    top: 0,
                    bottom: 0,
                    child: Opacity(
                      opacity: (pulled / _enough).clamp(0, 1),
                      child: Icon(
                        Icons.reply_rounded,
                        color: pulled >= _enough
                            ? ObbyColors.of(context).accent
                            : ObbyColors.of(context).muted,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
