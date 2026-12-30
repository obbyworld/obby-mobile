import 'package:obby_mobile/ui/reorder/reorder_row.dart';

/// The rows a reader can see, and where each one starts along the list.
final class ReorderLayout {
  new(this.all, {String? folded}) {
    for (final row in all) {
      _rows[row.id] = row;
      if (row.open && row.id != folded) _openGroups.add(row.id);
      if (row.scope != null) {
        (_siblings[(row.scope, row.group)] ??= []).add(row);
      }
      final hidden =
          row.group != null &&
          !_openGroups.contains(row.group) &&
          (!row.showsWhenClosed || row.group == folded);
      if (hidden) continue;
      _indexes[row.id] = visible.length;
      visible.add(row);
      starts.add(starts.last + row.extent);
    }
  }

  final List<ReorderRow> all;
  final visible = <ReorderRow>[];

  /// The start of each visible row, followed by the end of the last one.
  final starts = <double>[0];
  final _indexes = <String, int>{};
  final _rows = <String, ReorderRow>{};
  final _openGroups = <String>{};
  final _siblings = <(String?, String?), List<ReorderRow>>{};

  double get extent => starts.last;

  int? indexOf(String id) => _indexes[id];

  bool isOpen(String group) => _openGroups.contains(group);

  ReorderRow? find(String id) => _rows[id];

  /// The rows that share the level of [row], itself included.
  List<ReorderRow> _siblingsOf(ReorderRow row) =>
      _siblings[(row.scope, row.group)]!;

  /// The first item of [group], or null when it has none besides [without].
  String? firstIn(ReorderRow group, {String? without}) =>
      _siblings[(group.scope, group.id)]
          ?.where((row) => row.id != without)
          .firstOrNull
          ?.id;

  /// The row that follows [row] on its own level, skipping [without].
  String? after(ReorderRow row, {String? without}) {
    final siblings = _siblingsOf(row);
    return siblings
        .skip(siblings.indexOf(row) + 1)
        .where((other) => other.id != without)
        .firstOrNull
        ?.id;
  }

  Placement placementOf(ReorderRow row) =>
      Placement(group: row.group, before: after(row));

  /// One step up or down without dragging. The first and last item of a group
  /// step out of it, and a group is stepped over whole.
  ReorderMove? step(String id, {required bool forward}) {
    final row = find(id);
    if (row == null || row.scope == null) return null;
    final siblings = _siblingsOf(row);
    final index = siblings.indexOf(row);
    final neighbour = forward
        ? siblings.elementAtOrNull(index + 1)
        : index == 0
        ? null
        : siblings[index - 1];
    final header = row.group == null ? null : find(row.group!);
    final to = switch ((neighbour, header)) {
      (final neighbour?, _) => Placement(
        group: row.group,
        before: forward ? after(neighbour) : neighbour.id,
      ),
      (null, final header?) => Placement(
        before: forward ? after(header) : header.id,
      ),
      (null, null) => null,
    };
    if (to == null) return null;
    return ReorderMove(id, from: placementOf(row), to: to);
  }
}
