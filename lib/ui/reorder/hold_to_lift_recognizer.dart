import 'package:flutter/gestures.dart';

const holdToLift = Duration(milliseconds: 400);

/// Wins a pointer that rests for [holdToLift], and loses to a scroll before.
class HoldToLiftRecognizer extends DelayedMultiDragGestureRecognizer {
  new({super.debugOwner}) : super(delay: holdToLift);

  bool Function(PointerDownEvent)? mayLift;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && mayLift!(event);

  /// Flutter allows a mouse 1 px of wobble, too little for a hand that holds a
  /// button down, so we measure every pointer like a finger.
  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) => super
      .createNewPointerState(event.copyWith(kind: PointerDeviceKind.touch));
}
