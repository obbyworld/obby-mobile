import 'package:flutter/foundation.dart';

/// One line of a reorderable list, with the length it takes along the list.
///
/// Rows move only among the rows that share their [scope]. A row without a
/// scope, like a section header, stays where it is.
@immutable
final class ReorderRow {
  const new fixed(this.id, {required this.extent})
    : scope = null,
      group = null,
      isGroup = false,
      open = false,
      showsWhenClosed = false;

  const new item(
    this.id, {
    required this.extent,
    required String this.scope,
    this.group,
    this.showsWhenClosed = false,
  }) : isGroup = false,
       open = false;

  const new group(
    this.id, {
    required this.extent,
    required String this.scope,
    required this.open,
  }) : group = null,
       isGroup = true,
       showsWhenClosed = false;

  final String id;
  final double extent;
  final String? scope;

  /// The group header this row sits under.
  final String? group;
  final bool isGroup;
  final bool open;

  /// Keeps an item of a closed group on screen, like the selected channel.
  final bool showsWhenClosed;

  ReorderRow get opened =>
      ReorderRow.group(id, extent: extent, scope: scope!, open: true);
}

/// A place in the order: inside [group], or at the top level when it is null,
/// in front of the row [before], or at the end when that is null.
@immutable
final class Placement {
  const new({this.group, this.before});

  final String? group;
  final String? before;

  @override
  bool operator ==(Object other) =>
      other is Placement && other.group == group && other.before == before;

  @override
  int get hashCode => Object.hash(group, before);

  @override
  String toString() => '${group ?? 'top'} before ${before ?? 'end'}';
}

@immutable
final class ReorderMove {
  const new(this.id, {required this.from, required this.to});

  final String id;
  final Placement from;
  final Placement to;

  ReorderMove get reversed => ReorderMove(id, from: to, to: from);
}
