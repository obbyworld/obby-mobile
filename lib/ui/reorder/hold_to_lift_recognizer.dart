import 'package:flutter/gestures.dart';

const holdToLift = Duration(milliseconds: 400);
const dragSlop = 8.0;

/// Wins a pointer that rests for [holdToLift], and loses to a scroll before.
class HoldToLiftRecognizer extends DelayedMultiDragGestureRecognizer {
  new({super.debugOwner}) : super(delay: holdToLift) {
    gestureSettings = const DeviceGestureSettings(touchSlop: dragSlop);
  }

  bool Function(PointerDownEvent)? mayLift;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && mayLift!(event);
}
