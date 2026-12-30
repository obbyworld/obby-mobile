import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

@immutable
sealed class OrderNode {
  const new(this.id);

  final String id;
}

final class OrderItem extends OrderNode {
  const new(super.id);
}

final class OrderFolder extends OrderNode {
  const new(
    super.id, {
    required this.name,
    this.open = true,
    this.items = const [],
  });

  final String name;
  final bool open;
  final List<String> items;

  OrderFolder _with({String? name, bool? open, List<String>? items}) =>
      OrderFolder(
        id,
        name: name ?? this.name,
        open: open ?? this.open,
        items: List.unmodifiable(items ?? this.items),
      );
}

/// The reader's own order of a list, with folders one level deep.
///
/// Items are keys that the caller has already case folded. A key keeps its
/// place while its channel is not joined, so joining again puts it back.
@immutable
final class OrderTree {
  const new() : nodes = const [];

  new _(List<OrderNode> nodes) : nodes = List.unmodifiable(nodes);

  /// Reads what [toJson] wrote and drops every part it does not understand.
  factory fromJson(Object? json) {
    if (json is! List<Object?>) return const OrderTree();
    final seen = <String>{};
    return OrderTree._([
      for (final entry in json)
        if (entry case final String key when seen.add(key))
          OrderItem(key)
        else if (entry case {'id': final String id, 'name': final String name}
            when seen.add(id))
          OrderFolder(
            id,
            name: name,
            open: entry['open'] != false,
            items: List.unmodifiable([
              if (entry['items'] case final List<Object?> items)
                for (final item in items)
                  if (item case final String key when seen.add(key)) key,
            ]),
          ),
    ]);
  }

  final List<OrderNode> nodes;

  Iterable<OrderFolder> get folders => nodes.whereType<OrderFolder>();

  List<Object> toJson() => [
    for (final node in nodes)
      switch (node) {
        OrderItem(:final id) => id,
        OrderFolder(:final id, :final name, :final open, :final items) => {
          'id': id,
          'name': name,
          'open': open,
          'items': items,
        },
      },
  ];

  OrderFolder? folderOf(String key) =>
      folders.where((folder) => folder.items.contains(key)).firstOrNull;

  /// Adds the keys we have not seen before at the end, in the given order.
  OrderTree including(Iterable<String> keys) {
    final known = _ids;
    final added = [
      for (final key in keys)
        if (known.add(key)) OrderItem(key),
    ];
    return added.isEmpty ? this : OrderTree._([...nodes, ...added]);
  }

  /// Moves an item or a folder. A move that names an unknown row, or that puts
  /// a folder in a folder, changes nothing.
  OrderTree place(String id, Placement to) {
    if (id == to.before || !_ids.contains(id)) return this;
    final folder = folders.where((folder) => folder.id == id).firstOrNull;
    if (to.group case final group?) {
      if (folder != null || !folders.any((folder) => folder.id == group)) {
        return this;
      }
      return OrderTree._([
        for (final node in _without(id))
          if (node is OrderFolder && node.id == group)
            node._with(items: _insert(node.items, id, _isAt(to.before)))
          else
            node,
      ]);
    }
    return OrderTree._(
      _insert(
        _without(id),
        folder ?? OrderItem(id),
        (node) => node.id == to.before,
      ),
    );
  }

  /// Adds a folder at the end, or around [holding] where that item is now. Its
  /// id has a space, which no channel name or nick can hold.
  OrderTree createFolder(String name, {String? holding}) {
    final ids = _ids;
    var number = 1;
    while (ids.contains('folder $number')) {
      number++;
    }
    final id = 'folder $number';
    final home = holding == null ? null : folderOf(holding);
    final created = OrderTree._(
      _insert(
        nodes,
        OrderFolder(id, name: name),
        (node) => node.id == (home?.id ?? holding),
      ),
    );
    return holding == null
        ? created
        : created.place(holding, Placement(group: id));
  }

  OrderTree renameFolder(String id, String name) =>
      _updateFolder(id, (folder) => folder._with(name: name));

  OrderTree setFolderOpen(String id, {required bool open}) =>
      _updateFolder(id, (folder) => folder._with(open: open));

  /// Removes the folder and leaves its items in its place.
  OrderTree deleteFolder(String id) => OrderTree._([
    for (final node in nodes)
      if (node is OrderFolder && node.id == id)
        ...node.items.map(OrderItem.new)
      else
        node,
  ]);

  OrderTree _updateFolder(String id, OrderFolder Function(OrderFolder) edit) =>
      OrderTree._([
        for (final node in nodes)
          if (node is OrderFolder && node.id == id) edit(node) else node,
      ]);

  Set<String> get _ids => {
    for (final node in nodes) ...[
      node.id,
      if (node is OrderFolder) ...node.items,
    ],
  };

  List<OrderNode> _without(String id) => [
    for (final node in nodes)
      if (node.id != id)
        if (node is OrderFolder && node.items.contains(id))
          node._with(items: [...node.items.where((item) => item != id)])
        else
          node,
  ];
}

bool Function(String) _isAt(String? id) =>
    (item) => item == id;

List<T> _insert<T>(List<T> list, T value, bool Function(T) isBefore) {
  final index = list.indexWhere(isBefore);
  return [...list]..insert(index < 0 ? list.length : index, value);
}
