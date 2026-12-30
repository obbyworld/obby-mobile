import 'package:flutter/foundation.dart';

/// Why the timeline is where it is. Only a gesture leaves [following] or
/// [holding].
enum TimelineIntent { following, holding, free }

/// A place in the timeline that survives a restart, a rotation and new rows.
@immutable
class TimelinePosition {
  /// Puts the top of item [id] at [alignment], a fraction of the viewport's
  /// height. It is negative when the item starts above the viewport.
  const new(Object this.id, this.alignment);

  const new latest() : id = null, alignment = 1;

  final Object? id;
  final double alignment;

  bool get isLatest => id == null;

  @override
  bool operator ==(Object other) =>
      other is TimelinePosition &&
      other.id == id &&
      other.alignment == alignment;

  @override
  int get hashCode => Object.hash(id, alignment);

  @override
  String toString() => isLatest ? 'latest' : '$id at $alignment';
}

/// What the timeline asks the host to put into its items.
sealed class TimelineTarget {
  const new();
}

final class TimelineItemTarget extends TimelineTarget {
  const new(this.id);

  final Object id;
}

final class TimelineTimeTarget extends TimelineTarget {
  const new(this.time);

  final DateTime time;
}

final class TimelineLatestTarget extends TimelineTarget {
  const new();
}

/// The first and last item that are at least partly on screen.
typedef TimelineVisible = ({Object first, Object last});
