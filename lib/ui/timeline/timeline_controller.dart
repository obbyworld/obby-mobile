import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';

/// What a [TimelineController] steers. The timeline widget implements it.
abstract interface class TimelineHandle {
  TimelineIntent get intent;
  TimelinePosition get position;
  TimelineVisible? get visible;

  Future<bool> goTo(TimelineTarget target, {double alignment});
}

/// Owns the place of one timeline and outlives its widget.
///
/// It notifies when [intent] or [visible] changes.
class TimelineController extends ChangeNotifier {
  new({this._position = const TimelinePosition.latest()});

  static const _belowTheDay = 0.12;

  TimelineHandle? _handle;
  TimelinePosition _position;
  TimelineIntent _intent = TimelineIntent.following;
  TimelineVisible? _visible;

  TimelineIntent get intent => _intent;

  /// Save this to come back to the same text later.
  TimelinePosition get position => _handle?.position ?? _position;

  TimelineVisible? get visible => _visible;

  /// Puts the top of item [id] at [alignment], a fraction of the viewport.
  ///
  /// Completes with false when the item cannot be found, or when the reader
  /// scrolls away or jumps elsewhere before it arrives.
  Future<bool> jumpTo(Object id, {double alignment = 0.25}) =>
      _goTo(TimelineItemTarget(id), alignment);

  /// Puts the first item at or after [time] near the top.
  Future<bool> jumpToTime(DateTime time, {double alignment = _belowTheDay}) =>
      _goTo(TimelineTimeTarget(time), alignment);

  /// Goes to the newest item and follows new ones from there.
  Future<bool> jumpToLatest() => _goTo(const TimelineLatestTarget(), 1);

  Future<bool> _goTo(TimelineTarget target, double alignment) async =>
      await _handle?.goTo(target, alignment: alignment) ?? false;

  // The timeline widget calls the methods below.

  void attach(TimelineHandle handle) {
    _position = position;
    _handle = handle;
  }

  void detach(TimelineHandle handle) {
    if (_handle != handle) return;
    _position = handle.position;
    _handle = null;
  }

  void sync() {
    final handle = _handle;
    if (handle == null) return;
    if (_intent == handle.intent && _visible == handle.visible) return;
    _intent = handle.intent;
    _visible = handle.visible;
    notifyListeners();
  }
}
