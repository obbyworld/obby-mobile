import 'dart:ui';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/servers/facet_border.dart';
import 'package:obby_mobile/features/servers/server_rail.dart';
import 'package:obby_mobile/features/servers/server_rail_model.dart';
import 'package:obby_mobile/features/servers/server_tile.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const ConnectionPhase _ready = ConnectionPhase.registered;
const ConnectionPhase _gone = ConnectionPhase.disconnected;

const _entries = <RailEntry>[
  ServerEntry(id: 'a', name: 'Alder', phase: _ready, unread: 1),
  ServerEntry(id: 'b', name: 'Birch', phase: _ready, mentions: 3),
  BouncerEntry(
    control: ServerEntry(id: 'soju', name: 'soju', phase: _ready),
    networks: [
      ServerEntry(
        id: 'n1',
        name: 'Net one',
        phase: ConnectionPhase.negotiating,
      ),
      ServerEntry(id: 'n2', name: 'Net two', phase: _ready),
    ],
  ),
  ServerEntry(id: 'c', name: 'Cedar', phase: _gone),
  ServerEntry(
    id: 'd',
    name: 'Dogwood',
    phase: _gone,
    isOff: true,
    hasAlert: true,
  ),
];

class _Rail extends StatefulWidget {
  const new({this.axis = Axis.vertical});

  final Axis axis;

  @override
  State<_Rail> createState() => _RailState();
}

class _RailState extends State<_Rail> {
  OrderTree order = const OrderTree();
  String? selected = 'a';
  final reconnects = <String>[];

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: obbyTheme(Brightness.dark),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: ServerRail(
          axis: widget.axis,
          entries: _entries,
          order: order,
          selectedId: selected,
          pictureBuilder: (context, id, fallback) => fallback,
          onHome: () => setState(() => selected = null),
          onSelect: (id) => setState(() => selected = id),
          onAdd: () {},
          onReconnect: reconnects.add,
          onOrderChanged: (next) => setState(() => order = next),
        ),
      ),
    ),
  );
}

Finder _tile(String name) => find.byWidgetPredicate(
  (widget) => widget is ServerTile && widget.server.name == name,
);

double _sharpness(WidgetTester tester, String name) => tester
    .widgetList<CustomPaint>(
      find.descendant(of: _tile(name), matching: find.byType(CustomPaint)),
    )
    .map((paint) => paint.foregroundPainter)
    .whereType<FacetPlanesPainter>()
    .single
    .sharpness;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  test('every shape between square and stone fills its side edges', () {
    const rect = Rect.fromLTWH(10, 20, 48, 48);
    for (var sharpness = 0.0; sharpness <= 1; sharpness += 0.1) {
      final path = FacetBorder(sharpness: sharpness).getOuterPath(rect);
      final bounds = path.getBounds();
      expect(bounds.left, closeTo(rect.left, 0.1));
      expect(bounds.top, closeTo(rect.top, 0.1));
      expect(bounds.right, closeTo(rect.right, 0.1));
      expect(bounds.bottom, closeTo(rect.bottom, 0.1));
      expect(path.contains(rect.center), isTrue);
      expect(path.contains(rect.topLeft + const Offset(1, 1)), isFalse);
    }
  });

  testWidgets('a tile sharpens when it is selected', (tester) async {
    await tester.pumpWidget(const _Rail());
    expect(_sharpness(tester, 'Birch'), 0);
    await tester.tap(_tile('Birch'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(_sharpness(tester, 'Birch'), inExclusiveRange(0, 1));
    await _settle(tester);
    expect(_sharpness(tester, 'Birch'), 1);
    expect(_sharpness(tester, 'Alder'), 0);
  });

  testWidgets('with reduced motion a tile changes at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(const _Rail());
    await tester.tap(_tile('Birch'));
    await tester.pump();
    await tester.pump();
    expect(_sharpness(tester, 'Birch'), 1);
  });

  for (final axis in Axis.values) {
    testWidgets('dragging reorders a ${axis.name} rail', (tester) async {
      await tester.pumpWidget(_Rail(axis: axis));
      final gesture = await tester.startGesture(
        tester.getCenter(_tile('Birch')),
      );
      await tester.pump(const Duration(milliseconds: 410));
      final step = axis == Axis.vertical
          ? const Offset(0, -10)
          : const Offset(-10, 0);
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(step);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await _settle(tester);
      final order = tester.state<_RailState>(find.byType(_Rail)).order;
      expect(order.nodes.map((node) => node.id), [
        'b',
        'a',
        'bouncer:soju',
        'c',
        'd',
      ]);
    });
  }

  testWidgets('holding a network of a bouncer opens its own actions', (
    tester,
  ) async {
    await tester.pumpWidget(const _Rail());
    await tester.longPress(_tile('Net two'));
    await _settle(tester);
    expect(find.text('Net two'), findsOneWidget);
    expect(find.text('Move up'), findsOneWidget);
    await tester.tap(find.text('Move up'));
    await _settle(tester);
    final order = tester.state<_RailState>(find.byType(_Rail)).order;
    expect(order.nodes[1].id, 'bouncer:soju');
  });

  testWidgets('a lost server offers to reconnect', (tester) async {
    await tester.pumpWidget(const _Rail());
    await tester.longPress(_tile('Cedar'));
    await _settle(tester);
    await tester.tap(find.text('Reconnect to server'));
    await _settle(tester);
    expect(tester.state<_RailState>(find.byType(_Rail)).reconnects, ['c']);
  });

  testWidgets('a screen reader hears the state of a server on one node', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const _Rail());
    final node = tester.getSemantics(_tile('Birch'));
    final data = node.getSemanticsData();
    expect(data.label, 'Birch, 3 mentions');
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    final actions = [
      for (final id in data.customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label,
    ];
    expect(actions, contains('Move up'));
    expect(
      tester.getSemantics(_tile('Dogwood')).label,
      'Dogwood, turned off, Open Server Notices to see what went wrong',
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
