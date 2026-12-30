import 'package:obby_mobile/ui/reorder/drop_zones.dart';
import 'package:obby_mobile/ui/reorder/reorder_layout.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

/// One drag over a list that stays frozen until the drop.
final class ReorderSession {
  new(List<ReorderRow> rows, String id) : _rows = rows, _id = id {
    _zones = _measure();
    _target = _zones.origin;
  }

  final List<ReorderRow> _rows;
  final String _id;
  String? _openedGroup;
  late DropZones _zones;
  late DropTarget _target;

  DropZones get zones => _zones;
  ReorderLayout get layout => _zones.layout;
  DropTarget get target => _target;

  /// The group this drag opened by hovering it.
  String? get openedGroup => _openedGroup;

  /// The move a drop makes now, or null when the row is back where it was.
  ReorderMove? get move {
    final from = _zones.origin.slot;
    final to = _target.placement;
    return from == to ? null : ReorderMove(_id, from: from, to: to);
  }

  bool get landsInOpenedGroup =>
      _openedGroup != null && _target.placement.group == _openedGroup;

  /// Follows the finger, or gives the row its old place back when it left the
  /// list. Returns whether the target changed.
  bool track(double position, {required bool isOutside}) {
    final previous = _target;
    _target = isOutside ? _zones.origin : _zones.resolve(position, _target);
    return _target != previous;
  }

  /// Shows the items of [group] for the time of this drag, and hides those of
  /// the group that was opened before.
  void openGroup(String? group) {
    _openedGroup = group;
    final previous = _zones;
    _zones = _measure();
    _target = _zones.carryOver(_target, previous);
  }

  DropZones _measure() {
    final layout = ReorderLayout(_rows, alsoOpen: _openedGroup, folded: _id);
    return DropZones(layout, layout.find(_id)!);
  }
}
