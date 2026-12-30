import 'package:obby_mobile/ui/reorder/drop_zones.dart';
import 'package:obby_mobile/ui/reorder/reorder_layout.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

/// One drag over a list that stays frozen until the drop.
final class ReorderSession {
  new(List<ReorderRow> rows, String id) : _zones = _measure(rows, id) {
    _target = _zones.origin;
  }

  DropZones _zones;
  late DropTarget _target;

  DropZones get zones => _zones;
  ReorderLayout get layout => _zones.layout;
  DropTarget get target => _target;

  /// The group that takes the row now, or null at the top level.
  String? get group => _target.slot.group;

  /// The closed group that opens when the finger pauses here.
  String? get closedGroup =>
      group == null || layout.isOpen(group!) || _target == _zones.origin
      ? null
      : group;

  /// The move a drop makes now, or null when the row is back where it was.
  ReorderMove? get move {
    final from = _zones.origin.slot;
    return from == _target.slot
        ? null
        : ReorderMove(_zones.dragged.id, from: from, to: _target.slot);
  }

  /// Follows the finger, or gives the row its old place back when it left the
  /// list. Returns whether the target changed.
  bool track(double position, {required bool isOutside}) {
    final previous = _target;
    _target = isOutside ? _zones.origin : _zones.resolve(position, _target);
    return _target != previous;
  }

  void openGroup(String group) {
    _zones = _measure([
      for (final row in layout.all)
        if (row.id == group) row.opened else row,
    ], _zones.dragged.id);
    _target = _zones.topOf(group);
  }

  static DropZones _measure(List<ReorderRow> rows, String id) {
    final layout = ReorderLayout(rows, folded: id);
    return DropZones(layout, layout.find(id)!);
  }
}
