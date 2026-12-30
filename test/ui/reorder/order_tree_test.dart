import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

String _show(OrderTree tree) => [
  for (final node in tree.nodes)
    switch (node) {
      OrderItem(:final id) => id,
      OrderFolder(:final name, :final items) => '$name(${items.join(' ')})',
    },
].join(' ');

void main() {
  final tree = const OrderTree()
      .including(['#a', '#b', '#c', '#d'])
      .createFolder('F')
      .createFolder('G')
      .place('#c', const Placement(group: 'folder 1'))
      .place('#d', const Placement(group: 'folder 1'));

  test('a channel moves into, out of and between folders', () {
    expect(_show(tree), '#a #b F(#c #d) G()');
    expect(
      _show(tree.place('#a', const Placement(group: 'folder 1', before: '#d'))),
      '#b F(#c #a #d) G()',
    );
    expect(
      _show(tree.place('#c', const Placement(before: '#b'))),
      '#a #c #b F(#d) G()',
    );
    expect(
      _show(tree.place('#c', const Placement(group: 'folder 2'))),
      '#a #b F(#d) G(#c)',
    );
  });

  test('a folder moves with its channels and never into a folder', () {
    expect(
      _show(tree.place('folder 1', const Placement(before: '#a'))),
      'F(#c #d) #a #b G()',
    );
    expect(tree.place('folder 1', const Placement(group: 'folder 2')), tree);
  });

  test('a move that names an unknown row changes nothing', () {
    expect(tree.place('#x', const Placement()), tree);
    expect(tree.place('#a', const Placement(group: 'folder 9')), tree);
    expect(tree.place('#a', const Placement(before: '#a')), tree);
  });

  test('a move in front of a row that is gone goes to the end', () {
    expect(
      _show(tree.place('#a', const Placement(before: '#x'))),
      '#b F(#c #d) G() #a',
    );
  });

  test('new channels go to the end and known ones keep their place', () {
    expect(tree.including(['#d', '#b', '#a']), same(tree));
    expect(
      _show(tree.including(['#e', '#d', '#a', '#e'])),
      '#a #b F(#c #d) G() #e',
    );
  });

  test('a folder is created around a channel, where the channel was', () {
    expect(
      _show(tree.createFolder('H', holding: '#b')),
      startsWith('#a H(#b)'),
    );
    expect(
      _show(tree.createFolder('H', holding: '#d')),
      '#a #b H(#d) F(#c) G()',
    );
  });

  test('a deleted folder leaves its channels in its place', () {
    expect(_show(tree.deleteFolder('folder 1')), '#a #b #c #d G()');
  });

  test('renaming and closing touch one folder', () {
    final edited = tree
        .renameFolder('folder 1', 'Games')
        .setFolderOpen('folder 2', open: false);
    expect(_show(edited), '#a #b Games(#c #d) G()');
    expect(edited.folders.map((folder) => folder.open), [true, false]);
  });

  test('what is stored reads back the same', () {
    final stored = jsonEncode(
      tree.setFolderOpen('folder 1', open: false).toJson(),
    );
    final read = OrderTree.fromJson(jsonDecode(stored));
    expect(jsonEncode(read.toJson()), stored);
  });

  test('damaged storage loses only the damaged parts', () {
    final read = OrderTree.fromJson(
      jsonDecode(
        '["#a", 4, null, "#a", {"id": "folder 1"}, '
        '{"id": "folder 2", "name": "F", "items": ["#a", "#b", 7, {}]}]',
      ),
    );
    expect(_show(read), '#a F(#b)');
    expect(OrderTree.fromJson('#a').nodes, isEmpty);
    expect(OrderTree.fromJson(null).nodes, isEmpty);
  });
}
