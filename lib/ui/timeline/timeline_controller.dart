import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/timeline/timeline_layout.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';

typedef TimelineJump = Future<bool> Function(
  TimelineTarget target,
  double alignment,
);

/// Owns the place of one timeline and outlives its widget.
///
/// It notifies when [intent] or [visible] changes.
class TimelineController extends ChangeNotifier {
  new({this._position = const TimelinePosition.latest()});

  static const _belowTheDay = 0.12;

  TimelineLayout? _layout;
  TimelineJump? _jump;
  TimelinePosition _position;
  TimelineIntent _intent = TimelineIntent.following;
  TimelineVisible? _visible;

  TimelineIntent get intent => _intent;

  /// Save this to come back to the same text later.
  TimelinePosition get position => _layout?.position ?? _position;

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
      await _jump?.call(target, alignment) ?? false;

  // The timeline widget calls the methods below.

  void attach(TimelineLayout layout, TimelineJump jump) {
    _position = position;
    _layout = layout;
    _jump = jump;
  }

  void detach(TimelineLayout layout) {
    if (_layout != layout) return;
    _position = layout.position;
    _layout = null;
    _jump = null;
  }

  void sync() {
    final layout = _layout;
    if (layout == null) return;
    final items = layout.visibleItems;
    final visible = items.isEmpty
        ? null
        : (first: items.first.key, last: items.last.key);
    if (_intent == layout.intent && _visible == visible) return;
    _intent = layout.intent;
    _visible = visible;
    notifyListeners();
  }
}
