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
/// Wrap everything that has its own sideways gesture: sliders, maps, image
/// strips. The panes stay put at the end of a scroller too, until the finger
/// lifts and swipes again.
class SidewaysGesture extends StatefulWidget {
  const new({required this.child, super.key}) : _onlyWhenScrollable = false;

  /// For a block that scrolls only when it is wider than the screen, like code
  /// or a table. While it fits, a swipe on it moves the panes.
  const new scroller({required this.child, super.key})
    : _onlyWhenScrollable = true;

  final Widget child;
  final bool _onlyWhenScrollable;

  @override
  State<SidewaysGesture> createState() => _SidewaysGestureState();
}

class _SidewaysGestureState extends State<SidewaysGesture> {
  bool _overflows = false;

  bool _measure(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.horizontal) {
      _overflows = metrics.maxScrollExtent > metrics.minScrollExtent;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _measure,
        child: Listener(
          onPointerDown: (event) {
            if (widget._onlyWhenScrollable && !_overflows) return;
            PaneScope.maybeOf(context)?.controller.claim(event.pointer);
          },
          child: widget.child,
        ),
      );
}
