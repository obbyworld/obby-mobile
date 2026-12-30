import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/panes/list_divider.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_drag_recognizer.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/motion.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// A list, a chat and a side pane that stay alive and move as one.
///
/// A narrow window shows one pane and swipes between them. A wider one docks
/// the list, then the side pane. Every size uses the same widget tree, so a
/// resize keeps focus, text and scroll offsets.
///
/// Each pane is laid out above the keyboard and gets the safe areas it touches
/// as `MediaQuery.padding`.
class PanePager extends StatefulWidget {
  const new({
    required this.controller,
    required this.list,
    required this.chat,
    required this.listWidth,
    required this.onListWidthChanged,
    this.side,
    super.key,
  });

  final PaneController controller;
  final Widget list;
  final Widget chat;

  /// Null when the open chat has nothing to show beside it.
  final Widget? side;
  final double listWidth;
  final ValueChanged<double> onListWidthChanged;

  @override
  State<PanePager> createState() => _PanePagerState();
}

class _PanePagerState extends State<PanePager>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    animationBehavior: AnimationBehavior.preserve,
    value: 1,
  );
  late PaneLayout _layout;
  late Pane _front;

  Pane? _focused;
  Pane? _keyboardPane;
  double _keyboardHeight = 0;
  BuildContext? _flingingList;

  PaneController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
    _front = _layout.frontFor(_controller.pane);
  }

  @override
  void didUpdateWidget(PanePager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _controller) {
      oldWidget.controller.removeListener(_update);
      _controller.addListener(_update);
    }
    _measure();
    _front = _layout.frontFor(_controller.pane);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_update);
    _fade.dispose();
    super.dispose();
  }

  void _measure() {
    final media = MediaQuery.of(context);
    _layout = PaneLayout.of(
      media,
      direction: Directionality.of(context),
      hasSide: widget.side != null,
      listWidth: widget.listWidth,
    );
    _controller.attach(
      _layout,
      reduceMotion: reducesMotion(context),
      onJump: () => _fade.forward(from: 0),
    );
  }

  void _update() {
    final front = _layout.frontFor(_controller.pane);
    if (front != _front && _focused != null && !_reachable(_focused!, front)) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() => _front = front);
  }

  bool _reachable(Pane pane, Pane front) =>
      _layout.isReachable(pane, front: front);

  /// The keyboard belongs to the pane that was typed in until it has closed,
  /// and a swipe never changes the height of the panes it moves.
  void _placeKeyboard() {
    if (_controller.isMoving) return;
    _keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    if (_focused != null) {
      _keyboardPane = _focused;
    } else if (_keyboardHeight == 0) {
      _keyboardPane = null;
    }
  }

  void _onFocus(Pane pane, {required bool focused}) {
    if (focused) {
      setState(() => _focused = pane);
      _engage(pane);
    } else if (_focused == pane) {
      setState(() => _focused = null);
    }
  }

  /// Remembers which of the panes on screen is in use, so a window that gets
  /// narrow keeps that one.
  void _engage(Pane pane) {
    if (_controller.pane != pane && _layout.frontFor(pane) == _front) {
      _controller.show(pane);
    }
  }

  bool _isCurrentRoute() => ModalRoute.isCurrentOf(context) ?? true;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) =>
      !backEvent.isButtonEvent && _isCurrentRoute() && _controller.startBack();

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      _controller.updateBack(backEvent.progress);

  @override
  void handleCommitBackGesture() => _controller.commitBack();

  @override
  void handleCancelBackGesture() => _controller.cancel();

  bool _trackFling(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification) {
      _flingingList = notification.dragDetails == null
          ? notification.context
          : null;
    } else if (notification is ScrollEndNotification) {
      // The touch that stops a fling reaches the list first, and the pager has
      // to know that it landed on a moving list.
      scheduleMicrotask(() => _flingingList = null);
    }
    return false;
  }

  /// A list that was removed or hidden in the middle of a fling never reports
  /// its end.
  bool get _listIsFlinging => switch (_flingingList) {
    final list? =>
      list.mounted && TickerMode.getValuesNotifier(list).value.enabled,
    null => false,
  };

  bool _mayStart(PointerDownEvent event) {
    if (!_layout.canSwipe || _controller.isClaimed(event.pointer)) return false;
    if (_listIsFlinging) return false;
    final media = MediaQuery.of(context);
    final edges = media.systemGestureInsets;
    final bottom = math.max(edges.bottom, media.viewPadding.bottom);
    return event.position.dx >= edges.left &&
        event.position.dx <= media.size.width - edges.right &&
        event.position.dy < media.size.height - bottom;
  }

  @override
  Widget build(BuildContext context) {
    _placeKeyboard();
    final towardsSide = Directionality.of(context) == TextDirection.ltr
        ? -1.0
        : 1.0;
    return PopScope(
      canPop: _layout.behind(_controller.pane) == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _controller.back();
      },
      child: PaneScope(
        controller: _controller,
        listDocked: _layout.listDocked,
        sideDocked: _layout.sideDocked,
        child: ColoredBox(
          color: ObbyColors.of(context).chat,
          child: NotificationListener<ScrollNotification>(
            onNotification: _trackFling,
            child: _DragArea(
              mayStart: _mayStart,
              controller: _controller,
              towardsSide: towardsSide,
              child: FadeTransition(opacity: _fade, child: _buildPanes()),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPanes() {
    final colors = ObbyColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildPane(
          Pane.chat,
          colors.chat,
          Listener(
            onPointerDown: (_) => _engage(Pane.chat),
            child: widget.chat,
          ),
        ),
        _Scrim(
          controller: _controller,
          layout: _layout,
          color: colors.rail,
          semanticsLabel: MaterialLocalizations.of(context)
              .modalBarrierDismissLabel,
        ),
        _buildPane(Pane.list, colors.pane, widget.list),
        _buildPane(
          Pane.side,
          colors.pane,
          widget.side ?? const SizedBox.shrink(),
        ),
        if (_layout.canResizeList)
          PositionedDirectional(
            start: _layout.listWidth - ListDivider.width / 2,
            top: 0,
            bottom: 0,
            child: ListDivider(
              value: widget.listWidth,
              onChanged: widget.onListWidthChanged,
            ),
          ),
      ],
    );
  }

  Widget _buildPane(Pane pane, Color color, Widget child) {
    final media = MediaQuery.of(context);
    final direction = Directionality.of(context);
    final keyboard = pane == _keyboardPane ? _keyboardHeight : 0.0;
    final insets = _layout.insetsFor(pane, media.viewPadding, direction);
    return _MovingPane(
      pane: pane,
      layout: _layout,
      position: _controller.position,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        descendantsAreFocusable: _reachable(pane, _front),
        onFocusChange: (focused) => _onFocus(pane, focused: focused),
        child: Material(
          color: color,
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: MediaQuery(
              data: media.copyWith(
                viewInsets: EdgeInsets.zero,
                viewPadding: insets,
                padding: insets.copyWith(
                  bottom: math.max(0, insets.bottom - keyboard),
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Moves a pane without laying it out again, and lets it sleep off screen.
class _MovingPane extends StatelessWidget {
  const new({
    required this.pane,
    required this.layout,
    required this.position,
    required this.child,
  });

  final Pane pane;
  final PaneLayout layout;
  final Animation<double> position;
  final Widget child;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    start: 0,
    top: 0,
    bottom: 0,
    width: layout.widthOf(pane),
    child: AnimatedBuilder(
      animation: position,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final at = layout.clamp(position.value);
        final visible = layout.isVisible(pane, at);
        final start = layout.startOf(pane, at);
        return Transform.translate(
          offset: Offset(
            Directionality.of(context) == TextDirection.ltr ? start : -start,
            0,
          ),
          child: Offstage(
            offstage: !visible,
            child: TickerMode(enabled: visible, child: child!),
          ),
        );
      },
    ),
  );
}

class _Scrim extends StatelessWidget {
  const new({
    required this.controller,
    required this.layout,
    required this.color,
    required this.semanticsLabel,
  });

  final PaneController controller;
  final PaneLayout layout;
  final Color color;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller.position,
    builder: (context, _) {
      final cover = layout.coverAt(layout.clamp(controller.position.value));
      return Offstage(
        offstage: cover == 0,
        child: ModalBarrier(
          color: color.withValues(alpha: 0.7 * math.min(1, cover)),
          semanticsLabel: semanticsLabel,
          onDismiss: () => controller.show(Pane.chat),
        ),
      );
    },
  );
}

class _DragArea extends StatelessWidget {
  const new({
    required this.mayStart,
    required this.controller,
    required this.towardsSide,
    required this.child,
  });

  final bool Function(PointerDownEvent event) mayStart;
  final PaneController controller;

  /// The sign of the movement on screen that brings in the side pane.
  final double towardsSide;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    PaneDragRecognizer? drag;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: {
        PaneDragRecognizer:
            GestureRecognizerFactoryWithHandlers<PaneDragRecognizer>(
              () => PaneDragRecognizer(debugOwner: this),
              (recognizer) {
                drag = recognizer
                  ..mayStart = mayStart
                  ..catchesMovingPane = (() => controller.isCatchable)
                  ..onInterrupted = controller.cancel
                  ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                  ..onDown = (_) {
                    if (controller.isCatchable) controller.hold();
                  }
                  ..onStart = (_) {
                    controller
                      ..hold()
                      ..dragBy(recognizer.headStart * towardsSide);
                  }
                  ..onUpdate = (details) {
                    controller.dragBy(details.delta.dx * towardsSide);
                  }
                  ..onEnd = (details) {
                    controller.release(details.primaryVelocity! * towardsSide);
                  }
                  ..onCancel = () {
                    controller.release(0);
                  };
              },
            ),
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerMove: (event) => drag?.preview(event),
        child: AnimatedBuilder(
          animation: controller.position,
          builder: (context, child) =>
              IgnorePointer(ignoring: controller.isCatchable, child: child),
          child: child,
        ),
      ),
    );
  }
}
