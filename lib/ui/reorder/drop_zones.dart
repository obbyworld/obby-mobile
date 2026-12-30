import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/reorder/reorder_layout.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

/// Where the dragged row would land, and how the list shows it.
@immutable
final class DropTarget {
  const new({required this.gap, required this.slot, this.into, this.intoPlace});

  /// The rows part in front of this index, counted without the dragged row.
  final int gap;

  /// The place in the order that the gap stands for.
  final Placement slot;

  /// The group under the finger that would take the row, instead of the gap.
  final String? into;
  final Placement? intoPlace;

  Placement get placement => intoPlace ?? slot;

  DropTarget get slotOnly => DropTarget(gap: gap, slot: slot);

  @override
  bool operator ==(Object other) =>
      other is DropTarget &&
      other.gap == gap &&
      other.slot == slot &&
      other.into == into;

  @override
  int get hashCode => Object.hash(gap, slot, into);
}

/// Turns a finger position into a [DropTarget] by geometry alone.
final class DropZones {
  new(this.layout, this.dragged) {
    for (final row in layout.visible) {
      if (row.id == dragged.id) continue;
      others.add(row);
      _starts.add(_starts.last + row.extent);
    }
    _first = others.indexWhere((row) => row.scope == dragged.scope);
    _end = others.lastIndexWhere((row) => row.scope == dragged.scope) + 1;
  }

  final ReorderLayout layout;
  final ReorderRow dragged;

  /// The visible rows without the dragged one.
  final others = <ReorderRow>[];
  final _starts = <double>[0];
  late final int _first;
  late final int _end;

  DropTarget get origin => DropTarget(
    gap: layout.indexOf(dragged.id)!,
    slot: layout.placementOf(dragged),
  );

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

  /// The same gap after the visible rows changed, found by the row behind it.
  DropTarget carryOver(DropTarget target, DropZones previous) {
    final following = previous.others.elementAtOrNull(target.gap)?.id;
    final gap = following == null
        ? others.length
        : others.indexWhere((row) => row.id == following);
    return gap < 0 ? origin : DropTarget(gap: gap, slot: target.slot);
  }

  /// Finds the target for a finger at [position] while the rows are parted
  /// for [current]. A finger on the gap keeps it, so rows never flicker.
  DropTarget resolve(double position, DropTarget current) {
    if (_first < 0) return origin;
    final gap = gapStart(current);
    if (position >= gap && position < gap + dragged.extent) {
      return current.slotOnly;
    }
    final at = position < gap ? position : position - dragged.extent;
    if (at < _starts[_first]) {
      return DropTarget(
        gap: _first,
        slot: Placement(before: others[_first].id),
      );
    }
    if (at >= _starts[_end]) {
      return DropTarget(gap: _end, slot: const Placement());
    }
    final index = _starts.lastIndexWhere((start) => start <= at);
    return dragged.isGroup
        ? _besideWholeGroup(index, at)
        : others[index].isGroup
        ? _aroundHeader(index, at, current)
        : _besideItem(index, at);
  }

  double _fraction(int index, double at) =>
      (at - _starts[index]) / others[index].extent;

  DropTarget _besideItem(int index, double at) {
    final row = others[index];
    final isBefore = _fraction(index, at) < 0.5;
    return DropTarget(
      gap: isBefore ? index : index + 1,
      slot: Placement(
        group: row.group,
        before: isBefore ? row.id : layout.after(row, without: dragged.id),
      ),
    );
  }

  DropTarget _aroundHeader(int index, double at, DropTarget current) {
    final header = others[index];
    final fraction = _fraction(index, at);
    if (fraction < 0.25) {
      return DropTarget(
        gap: index,
        slot: Placement(before: header.id),
      );
    }
    final firstInside = Placement(
      group: header.id,
      before: layout.firstIn(header.id, without: dragged.id),
    );
    if (fraction < 0.75) {
      return DropTarget(
        gap: current.gap,
        slot: current.slot,
        into: header.id,
        intoPlace: firstInside,
      );
    }
    final showsItems =
        layout.isOpen(header.id) ||
        others.elementAtOrNull(index + 1)?.group == header.id;
    return DropTarget(
      gap: index + 1,
      slot: showsItems
          ? firstInside
          : Placement(before: layout.after(header, without: dragged.id)),
    );
  }

  DropTarget _besideWholeGroup(int index, double at) {
    final group = others[index].group ?? others[index].id;
    final start = others.indexWhere((row) => row.id == group);
    final end =
        1 +
        others.lastIndexWhere((row) => row.id == group || row.group == group);
    final isBefore = at < (_starts[start] + _starts[end]) / 2;
    return DropTarget(
      gap: isBefore ? start : end,
      slot: Placement(
        before: isBefore
            ? group
            : layout.after(others[start], without: dragged.id),
      ),
    );
  }
}
