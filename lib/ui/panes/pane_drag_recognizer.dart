import 'package:flutter/gestures.dart';

/// A sideways drag that needs twice as much horizontal as vertical movement.
class PaneDragRecognizer extends HorizontalDragGestureRecognizer {
  new({super.debugOwner})
    : super(
        supportedDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
      ) {
    onlyAcceptDragOnThreshold = true;
  }

  late bool Function(PointerDownEvent event) mayStart;
  late bool Function() catchesMovingPane;

  /// The system took the touch away, so nobody released anything.
  late void Function() onInterrupted;

  final _origins = <int, Offset>{};
  Offset _moved = Offset.zero;
  double _lastStep = 0;
  double _slop = 0;
  bool _caught = false;

  /// How far the finger went past the slop before the drag could start. We add
  /// it to the first movement so a fast swipe loses nothing but the slop.
  double get headStart {
    final past = (_moved.dx.abs() - _slop).clamp(0.0, _lastStep.abs());
    return past * _moved.dx.sign;
  }

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event is PointerDownEvent &&
      mayStart(event) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_origins.isEmpty) {
      _moved = Offset.zero;
      _caught = catchesMovingPane();
      _slop = _caught ? 0 : computeHitSlop(event.kind, gestureSettings);
    }
    _origins[event.pointer] = event.position;
    super.addAllowedPointer(event);
    if (_caught) resolvePointer(event.pointer, GestureDisposition.accepted);
  }

  /// Looks at a movement before any other recognizer does. A list deeper in the
  /// tree is asked first by default, so it would win a fast swipe that is a
  /// little diagonal.
  void preview(PointerMoveEvent event) {
    final origin = _origins[event.pointer];
    if (origin == null) return;
    _moved = event.position - origin;
    _lastStep = event.delta.dx;
    if (_isSideways) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
    }
  }

  bool get _isSideways =>
      _caught ||
      _moved.dx.abs() > _slop && _moved.dx.abs() >= 2 * _moved.dy.abs();

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => _isSideways;

  /// A slow pull back has to count too, so every speed is reported.
  @override
  bool isFlingGesture(VelocityEstimate estimate, PointerDeviceKind kind) =>
      estimate.pixelsPerSecond.dx != 0;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) onInterrupted();
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _origins.clear();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    _origins.remove(pointer);
    super.rejectGesture(pointer);
  }
}
