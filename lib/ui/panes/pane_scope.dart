import 'package:flutter/widgets.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';

/// Tells the content of a pane which panes are on screen all the time, so a
/// header shows a back or a members button only when it does something.
class PaneScope extends InheritedWidget {
  const new({
    required this.controller,
    required this.listDocked,
    required this.sideDocked,
    required super.child,
    super.key,
  });

  static PaneScope of(BuildContext context) => maybeOf(context)!;

  static PaneScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneScope>();

  final PaneController controller;
  final bool listDocked;
  final bool sideDocked;

  @override
  bool updateShouldNotify(PaneScope oldWidget) =>
      controller != oldWidget.controller ||
      listDocked != oldWidget.listDocked ||
      sideDocked != oldWidget.sideDocked;
}

/// Keeps a touch that starts on [child] from ever moving the panes.
///
/// Wrap everything that has its own sideways gesture: code, tables, image
/// strips, sliders. The panes stay put at the end of a scroller too, until the
/// finger lifts and swipes again. A scroller that fits lets the panes move.
class SidewaysGesture extends StatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  State<SidewaysGesture> createState() => _SidewaysGestureState();
}

class _SidewaysGestureState extends State<SidewaysGesture> {
  bool _fits = false;

  bool _measure(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.horizontal) {
      _fits = metrics.maxScrollExtent <= metrics.minScrollExtent;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _measure,
        child: Listener(
          onPointerDown: (event) {
            if (_fits) return;
            PaneScope.maybeOf(context)?.controller.claim(event.pointer);
          },
          child: widget.child,
        ),
      );
}
