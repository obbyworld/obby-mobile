import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';

/// Speeds in logical pixels per second.
const _commitSpeed = 300.0;
const _reverseSpeed = 50.0;

/// A pane this close to its place counts as arrived, so a tap or a scroll that
/// follows a swipe goes to the content and not to the pager.
const _arrivedWithin = 18.0;

final _spring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 220),
);

/// Where a released pane goes. [velocity] is positive towards the side pane and
/// [origin] is the pane that was open before the gesture.
Pane settledPane({
  required double position,
  required Pane origin,
  required double velocity,
}) {
  final low = position.floor();
  final high = position.ceil();
  final leavesUpwards = origin.index <= low;
  final near = leavesUpwards ? low : high;
  final far = leavesUpwards ? high : low;
  final outward = leavesUpwards ? velocity : -velocity;
  final commits =
      outward > _commitSpeed ||
      outward >= -_reverseSpeed && (position - near).abs() > 0.5;
  return Pane.values[commits ? far : near];
}

enum _Motion { rest, held, settling }

/// The one position that the finger, the buttons and the system's back gesture
/// move.
///
/// It tells its listeners when [pane] or [isMoving] changes. Listen to
/// [position] to follow every frame.
class PaneController extends ChangeNotifier {
  new({required TickerProvider vsync, this._backInSide})
    : _motion = AnimationController.unbounded(vsync: vsync) {
    _motion.addStatusListener((status) {
      if (status.isCompleted && _state == _Motion.settling) _rest();
    });
  }

  final AnimationController _motion;

  /// What shows again what the side pane held before, or null when that is
  /// nothing.
  final VoidCallback? Function()? _backInSide;
  Pane _pane = Pane.list;
  Pane _origin = Pane.list;
  _Motion _state = _Motion.rest;

  /// Where the finger would have put the pane without limits, so a drag past
  /// the end does not lose track of the finger on its way back.
  double _finger = 0;
  (double, double) _reach = (0, 0);
  (double, double) _back = (0, 0);
  int? _claimedPointer;

  PaneLayout? _layout;
  bool _reduceMotion = false;
  VoidCallback? _onJump;

  /// The pager hands over the geometry it is about to lay out.
  void attach(
    PaneLayout layout, {
    required bool reduceMotion,
    required VoidCallback onJump,
  }) {
    _layout = layout;
    _reduceMotion = reduceMotion;
    _onJump = onJump;
  }

  Animation<double> get position => _motion.view;

  /// The pane that was asked for last. A window that shows it docked keeps it
  /// in mind, so a smaller window comes back to it.
  Pane get pane => _pane;

  bool get isMoving => _state != _Motion.rest;

  /// Whether a new touch takes hold of the moving pane.
  bool get isCatchable {
    if (_state != _Motion.settling) return false;
    final layout = _layout!;
    final left = layout.clamp(_motion.value) - layout.clamp(_target);
    return left.abs() * layout.travelAt(_motion.value) > _arrivedWithin;
  }

  double get _target => _pane.index.toDouble();

  void show(Pane pane) => _settle(pane, 0);

  bool shows(Pane pane) =>
      _layout?.isReachable(pane, front: _layout!.frontFor(_pane)) ?? false;

  bool get showsSide => shows(.side);

  VoidCallback? get _wayBack {
    if (showsSide) {
      if (_backInSide?.call() case final goBack?) return goBack;
    }
    return switch (_layout?.behind(_pane)) {
      final previous? => () => show(previous),
      null => null,
    };
  }

  bool get canGoBack => _wayBack != null;

  /// Goes to what was in the side pane before, or to the pane behind this one.
  void back() {
    _wayBack?.call();
    // A gesture has moved the pane that stays.
    cancel();
  }

  /// Keeps the gesture that starts with [pointer] away from the panes.
  // ignore: use_setters_to_change_properties
  void claim(int pointer) => _claimedPointer = pointer;

  bool isClaimed(int pointer) => pointer == _claimedPointer;

  void hold() {
    final layout = _layout!;
    _motion.stop();
    _finger = layout.clamp(_motion.value);
    _motion.value = _finger;
    final nearest = _finger.roundToDouble();
    _reach = (layout.clamp(nearest - 1), layout.clamp(nearest + 1));
    _enter(_Motion.held);
  }

  /// Moves the held panes by [distance] logical pixels towards the side pane.
  void dragBy(double distance) {
    if (_state != _Motion.held) return;
    _finger = _layout!.shift(_finger, distance);
    _motion.value = _finger.clamp(_reach.$1, _reach.$2);
  }

  void release(double velocity) {
    if (_state != _Motion.held) return;
    _settle(
      settledPane(
        position: _motion.value,
        origin: _layout!.frontFor(_origin),
        velocity: velocity,
      ),
      velocity,
    );
  }

  /// Puts the panes back, for a gesture that the system took away.
  void cancel() {
    if (_state == _Motion.held) _settle(_layout!.frontFor(_origin), 0);
  }

  /// Starts to follow the system's back gesture. Returns false when there is no
  /// pane to go back to.
  bool startBack() {
    final previous = _layout?.behind(_pane);
    if (previous == null) return false;
    hold();
    _back = (_finger, previous.index.toDouble());
    return true;
  }

  void updateBack(double progress) {
    if (_state != _Motion.held) return;
    final (start, end) = _back;
    _motion.value = start + (end - start) * progress;
  }

  void commitBack() {
    if (_state == _Motion.held) back();
  }

  void _settle(Pane pane, double velocity) {
    final layout = _layout;
    final end = layout?.clamp(pane.index.toDouble());
    final start = layout?.clamp(_motion.value);
    final changed = pane != _pane;
    _pane = pane;
    if (layout == null || start == end) {
      _motion.value = _target;
      return _rest(changed: changed);
    }
    if (_reduceMotion) {
      _motion.value = _target;
      _onJump!();
      return _rest(changed: changed);
    }
    final travel = layout.travelAt(start!);
    _motion.value = start;
    _state = _Motion.settling;
    _motion.animateWith(
      ClampedSimulation(
        SpringSimulation(
          _spring,
          start,
          end!,
          velocity / travel,
          snapToEnd: true,
          tolerance: Tolerance(distance: 0.5 / travel, velocity: 0.1),
        ),
        xMin: start < end ? start.floorToDouble() : end,
        xMax: start < end ? end : start.ceilToDouble(),
      ),
    );
    notifyListeners();
  }

  void _rest({bool changed = false}) {
    _motion.stop();
    _motion.value = _target;
    _origin = _pane;
    if (changed || _state != _Motion.rest) {
      _state = _Motion.rest;
      notifyListeners();
    }
  }

  void _enter(_Motion state) {
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }
}
