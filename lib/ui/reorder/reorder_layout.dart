import 'package:obby_mobile/ui/reorder/reorder_row.dart';

/// The rows a reader can see, and where each one starts along the list.
final class ReorderLayout {
  new(this.all, {this.alsoOpen, this.folded}) {
    final openGroups = {
      for (final row in all)
        if (row.isGroup && row.id != folded && (row.open || row.id == alsoOpen))
          row.id,
    };
    for (final row in all) {
      final hidden =
          row.group != null &&
          !openGroups.contains(row.group) &&
          (!row.showsWhenClosed || row.group == folded);
      if (hidden) continue;
      _indexes[row.id] = visible.length;
      visible.add(row);
      starts.add(starts.last + row.extent);
    }
    _openGroups = openGroups;
  }

  final List<ReorderRow> all;

  /// A closed group that shows its items for now, because a row hovers it.
  final String? alsoOpen;

  /// An open group that hides its items for now, because it is being dragged.
  final String? folded;

  final visible = <ReorderRow>[];

  /// The start of each visible row, followed by the end of the last one.
  final starts = <double>[0];
  final _indexes = <String, int>{};
  late final Set<String> _openGroups;

  double get extent => starts.last;

  int? indexOf(String id) => _indexes[id];

  bool isOpen(String group) => _openGroups.contains(group);

  ReorderRow? find(String id) => all.where((row) => row.id == id).firstOrNull;

  /// The rows that share the level of [row], itself included.
  List<ReorderRow> siblingsOf(ReorderRow row) => [
    for (final other in all)
      if (other.scope == row.scope && other.group == row.group) other,
  ];

  /// The first item of [group], or null when it has none besides [without].
  String? firstIn(String group, {String? without}) => all
      .where((row) => row.group == group && row.id != without)
      .firstOrNull
      ?.id;

  /// The row that follows [row] on its own level, skipping [without].
  String? after(ReorderRow row, {String? without}) {
    final siblings = siblingsOf(row);
    final index = siblings.indexWhere((other) => other.id == row.id);
    return siblings
        .skip(index + 1)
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
    final siblings = siblingsOf(row);
    final index = siblings.indexWhere((other) => other.id == id);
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
