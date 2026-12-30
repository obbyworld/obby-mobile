import 'dart:math';

const _zone = 72.0;
const _topSpeed = 1400.0;
const _rampSeconds = 0.8;

/// The scroll speed, in pixels per second, for a finger at [position] in a
/// viewport of length [extent]. It grows with the depth in the edge zone and
/// with the time the list has been scrolling.
///
/// A row picked up next to an edge starts inside the zone, so its zone begins
/// at [pickedUpAt] and the list rests until the finger moves outward.
double edgeScrollSpeed({
  required double position,
  required double extent,
  required double pickedUpAt,
  required double seconds,
}) {
  final zone = min(_zone, extent / 5);
  final towardsEnd = _depth(extent - position, min(zone, extent - pickedUpAt));
  final towardsStart = _depth(position, min(zone, pickedUpAt));
  final depth = towardsEnd - towardsStart;
  final ramp = 0.25 + 0.75 * min(1, seconds / _rampSeconds);
  return _topSpeed * depth * depth.abs() * ramp;
}

double _depth(double distance, double zone) {
  if (distance >= zone) return 0;
  return zone <= 0 ? 1 : min(1, (zone - distance) / zone);
}
