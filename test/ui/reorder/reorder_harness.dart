import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/drop_slot.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_list.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const itemExtent = 56.0;
const headerExtent = 48.0;
const indent = 20.0;
const fixedTop = 'section top';
const fixedEnd = 'section end';

/// 300 rows: 20 folders with 14 channels each, a loose channel between them.
OrderTree bigTree({bool Function(int)? isOpen}) {
  var tree = const OrderTree().including([
    for (var i = 0; i < 20; i++) ...[
      '#loose$i',
      for (var j = 0; j < 14; j++) '#$i-$j',
    ],
  ]);
  for (var i = 0; i < 20; i++) {
    tree = tree.createFolder('Folder $i', holding: '#$i-0');
    for (var j = 1; j < 14; j++) {
      tree = tree.place('#$i-$j', Placement(group: 'folder ${i + 1}'));
    }
    tree = tree.setFolderOpen('folder ${i + 1}', open: isOpen?.call(i) ?? true);
  }
  return tree;
}

OrderTree smallTree({bool open = true}) => const OrderTree()
    .including(['#a', '#b', '#c', '#d', '#e', '#f'])
    .createFolder('F', holding: '#c')
    .place('#d', const Placement(group: 'folder 1'))
    .setFolderOpen('folder 1', open: open);

List<ReorderRow> rowsOf(OrderTree tree) => [
  const ReorderRow.fixed(fixedTop, extent: headerExtent),
  for (final node in tree.nodes)
    ...switch (node) {
      OrderItem(:final id) => [
        ReorderRow.item(id, extent: itemExtent, scope: 'tree'),
      ],
      OrderFolder(:final id, :final open, :final items) => [
        ReorderRow.group(id, extent: headerExtent, scope: 'tree', open: open),
        for (final item in items)
          ReorderRow.item(item, extent: itemExtent, scope: 'tree', group: id),
      ],
    },
  const ReorderRow.fixed(fixedEnd, extent: headerExtent),
];

class ReorderHarness extends StatefulWidget {
  const new({
    required this.tree,
    this.textDirection = TextDirection.ltr,
    this.width = 320,
    super.key,
  });

  final OrderTree tree;
  final TextDirection textDirection;
  final double width;

  @override
  State<ReorderHarness> createState() => ReorderHarnessState();
}

class ReorderHarnessState extends State<ReorderHarness> {
  late OrderTree tree = widget.tree;
  final actions = <String>[];
  final moves = <ReorderMove>[];
  final taps = <String>[];
  final toGroup = <String>[];

  void replace(OrderTree next) => setState(() => tree = next);

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: obbyTheme(Brightness.dark),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    home: Directionality(
      textDirection: widget.textDirection,
      child: Scaffold(
        body: Align(
          alignment: AlignmentDirectional.topStart,
          child: SizedBox(
            width: widget.width,
            child: ReorderList(
              rows: rowsOf(tree),
              background: const Color(0xFFFFFFFF),
              groupIndent: indent,
              groupName: (id) =>
                  tree.folders.singleWhere((folder) => folder.id == id).name,
              onActions: (id, _) => actions.add(id),
              moveToGroup: (id) =>
                  () => toGroup.add(id),
              onGroupOpened: (id) =>
                  replace(tree.setFolderOpen(id, open: true)),
              onMove: (move) {
                moves.add(move);
                replace(tree.place(move.id, move.to));
              },
              builder: (context, row, phase) => GestureDetector(
                key: ValueKey('${phase.name} ${row.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => taps.add(row.id),
                child: Text(row.id),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Finder resting(String id) => find.byKey(ValueKey('resting $id'));
Finder lifted(String id) => find.byKey(ValueKey('lifted $id'));
Finder receiving(String id) => find.byKey(ValueKey('receiving $id'));
Finder get anyLifted => find.byWidgetPredicate(
  (widget) => switch (widget.key) {
    ValueKey(:final String value) => value.startsWith('lifted '),
    _ => false,
  },
);

extension ReorderTester on WidgetTester {
  ReorderHarnessState get harness => state(find.byType(ReorderHarness));

  ScrollPosition get scroll =>
      state<ScrollableState>(find.byType(Scrollable).first).position;

  Rect get viewport => getRect(find.byType(CustomScrollView));

  DropSlotPainter? get _slotPainter =>
      widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.foregroundPainter)
          .whereType<DropSlotPainter>()
          .firstOrNull;

  /// The marked gap on screen.
  Rect? get slot {
    final painter = _slotPainter;
    if (painter == null) return null;
    return Rect.fromLTWH(
      viewport.left + painter.indent,
      viewport.top + painter.start - scroll.pixels,
      viewport.width - painter.indent,
      painter.extent,
    );
  }

  bool get slotIsInFolder => _slotPainter!.indent > 0;

  String? get receivingId =>
      widgetList(
            find.byWidgetPredicate(
              (widget) => switch (widget.key) {
                ValueKey(:final String value) => value.startsWith('receiving '),
                _ => false,
              },
            ),
          )
          .map(
            (widget) => (widget.key! as ValueKey<String>).value.substring(
              'receiving '.length,
            ),
          )
          .firstOrNull;

  /// The ids on screen from top to bottom, with the place where each is drawn.
  List<(String, double)> get shownRows {
    final rows = <(String, double)>[];
    for (final element
        in find
            .byWidgetPredicate(
              (widget) => switch (widget.key) {
                ValueKey(:final String value) => RegExp(
                  '^(resting|receiving) ',
                ).hasMatch(value),
                _ => false,
              },
            )
            .evaluate()) {
      final key = (element.widget.key! as ValueKey<String>).value;
      final id = key.substring(key.indexOf(' ') + 1);
      final box = element.renderObject! as RenderBox;
      rows.add((id, box.localToGlobal(Offset.zero).dy));
    }
    return rows..sort((a, b) => a.$2.compareTo(b.$2));
  }

  Future<TestGesture> hold(
    String id, {
    Offset at = const Offset(40, 20),
  }) async {
    final gesture = await startGesture(getTopLeft(resting(id)) + at);
    await pump(const Duration(milliseconds: 410));
    return gesture;
  }

  /// Moves in frames of 16 ms and calls [eachFrame] after every one.
  Future<void> glide(
    TestGesture gesture,
    Offset from,
    Offset to, {
    int frames = 20,
    void Function(Offset finger)? eachFrame,
  }) async {
    for (var i = 1; i <= frames; i++) {
      final finger = Offset.lerp(from, to, i / frames)!;
      await gesture.moveTo(finger);
      await pump(const Duration(milliseconds: 16));
      eachFrame?.call(finger);
    }
  }
}

String show(OrderTree tree) => [
  for (final node in tree.nodes)
    switch (node) {
      OrderItem(:final id) => id,
      OrderFolder(:final id, :final items) => '$id(${items.join(' ')})',
    },
].join(' ');

const touchPlatforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});
