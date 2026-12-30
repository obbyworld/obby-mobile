import 'package:obby_mobile/ui/reorder/reorder_layout.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

/// Where the dragged row would land: the rows part in front of the index `gap`,
/// counted without the dragged row, and the gap stands for `slot`.
typedef DropTarget = ({int gap, Placement slot});

/// Turns a finger position into a [DropTarget] by geometry alone.
final class DropZones {
  new(this.layout, this.dragged) {
    for (final row in layout.visible) {
      if (row.id == dragged.id) continue;
      _others.add(row);
      _starts.add(_starts.last + row.extent);
    }
    _first = _others.indexWhere((row) => row.scope == dragged.scope);
    _end = _others.lastIndexWhere((row) => row.scope == dragged.scope) + 1;
  }

  final ReorderLayout layout;
  final ReorderRow dragged;

  /// The visible rows without the dragged one.
  final _others = <ReorderRow>[];
  final _starts = <double>[0];
  late final int _first;
  late final int _end;

  DropTarget get origin =>
      (gap: layout.indexOf(dragged.id)!, slot: layout.placementOf(dragged));

  double gapStart(DropTarget target) => _starts[target.gap];

  /// The stretch of the list that takes the dragged row.
  (double, double) get reach => _first < 0
      ? (gapStart(origin), gapStart(origin) + dragged.extent)
      : (_starts[_first], _starts[_end] + dragged.extent);

  /// How far a row moves from its place in [layout] to make room for the gap.
  double shiftOf(String id, DropTarget target) {
    final index = layout.indexOf(id)!;
    final from = layout.indexOf(dragged.id)!;
    if (index == from) return 0;
    final withoutDragged = index > from ? index - 1 : index;
    return (index > from ? -dragged.extent : 0) +
        (withoutDragged >= target.gap ? dragged.extent : 0);
  }

  /// The place right under the header of [group].
  DropTarget topOf(String group) =>
      _topAt(_others.indexWhere((row) => row.id == group));

  DropTarget _topAt(int header) => (
    gap: header + 1,
    slot: Placement(
      group: _others[header].id,
      before: layout.firstIn(_others[header], without: dragged.id),
    ),
  );

  /// Finds the target for a finger at [position] while the rows are parted
  /// for [current]. A finger on the gap keeps it, so rows never flicker.
  DropTarget resolve(double position, DropTarget current) {
    if (_first < 0) return origin;
    final gap = gapStart(current);
    if (position >= gap && position < gap + dragged.extent) return current;
    final at = position < gap ? position : position - dragged.extent;
    if (at < _starts[_first]) {
      return (gap: _first, slot: Placement(before: _others[_first].id));
    }
    if (at >= _starts[_end]) return (gap: _end, slot: const Placement());
    final index = _starts.lastIndexWhere((start) => start <= at);
    return dragged.isGroup
        ? _besideWholeGroup(index, at)
        : _others[index].isGroup
        ? _aroundHeader(index, at)
        : _besideItem(index, at);
  }

  double _fraction(int index, double at) =>
      (at - _starts[index]) / _others[index].extent;

  String? _after(ReorderRow row) => layout.after(row, without: dragged.id);

  DropTarget _besideItem(int index, double at) {
    final row = _others[index];
    final isBefore = _fraction(index, at) < 0.5;
    return (
      gap: isBefore ? index : index + 1,
      slot: Placement(
        group: row.group,
        before: isBefore ? row.id : _after(row),
      ),
    );
  }

  DropTarget _aroundHeader(int index, double at) {
    final header = _others[index];
    final fraction = _fraction(index, at);
    if (fraction < 0.25) {
      return (gap: index, slot: Placement(before: header.id));
    }
    final showsItems =
        layout.isOpen(header.id) ||
        _others.elementAtOrNull(index + 1)?.group == header.id;
    return fraction < 0.75 || showsItems
        ? _topAt(index)
        : (gap: index + 1, slot: Placement(before: _after(header)));
  }

  DropTarget _besideWholeGroup(int index, double at) {
    final group = _others[index].group ?? _others[index].id;
    final start = _others.indexWhere((row) => row.id == group);
    final end =
        1 +
        _others.lastIndexWhere((row) => row.id == group || row.group == group);
    final isBefore = at < (_starts[start] + _starts[end]) / 2;
    return (
      gap: isBefore ? start : end,
      slot: Placement(before: isBefore ? group : _after(_others[start])),
    );
  }
}
