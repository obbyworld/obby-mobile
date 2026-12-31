import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/panes/pane_pager.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const phone = Size(390, 844);
const frame = Duration(milliseconds: 16);

/// The distance a finger moves before a widget test takes it for a drag.
const slop = 18.0;

final Finder list = find.byKey(const ValueKey('list'));
final Finder chat = find.byKey(const ValueKey('chat'));
final Finder side = find.byKey(const ValueKey('side'));
final Finder code = find.byKey(const ValueKey('code'));

extension PaneTester on WidgetTester {
  Future<PaneController> pumpPanes({
    Size size = phone,
    Pane initialPane = Pane.chat,
    bool hasSide = true,
    TextDirection direction = TextDirection.ltr,
    VoidCallback? onChatBuilt,
    Widget? list,
  }) async {
    resize(size);
    addTearDown(view.reset);
    await pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Directionality(
          textDirection: direction,
          child: _Host(
            initialPane: initialPane,
            hasSide: hasSide,
            onChatBuilt: onChatBuilt,
            list: list,
          ),
        ),
      ),
    );
    return state<_HostState>(find.byType(_Host)).controller;
  }

  void resize(Size size) {
    view
      ..devicePixelRatio = 1
      ..physicalSize = size;
  }

  /// The left edge of a pane, on screen or not.
  double startOf(Pane pane) => getTopLeft(anywhere(pane)).dx;

  double scrollOffset(Pane pane) => state<ScrollableState>(
    find
        .descendant(
          of: anywhere(pane),
          matching: find.byWidgetPredicate(
            (widget) => widget is Scrollable && widget.axis == Axis.vertical,
            skipOffstage: false,
          ),
          skipOffstage: false,
        )
        .first,
  ).position.pixels;

  /// Drags along [steps], one per frame, with matching timestamps.
  Future<Drag> dragPanes(Offset start, List<Offset> steps) async {
    final drag = Drag(this, await startGesture(start));
    await drag.move(steps);
    return drag;
  }

  Future<void> systemBack(String method, [Map<String, Object?>? event]) =>
      binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, event)),
        (_) {},
      );

  Future<void> systemBackTo(double progress, {bool start = false}) =>
      systemBack(start ? 'startBackGesture' : 'updateBackGestureProgress', {
        'touchOffset': [5.0 + 300 * progress, 300.0],
        'progress': progress,
        'swipeEdge': 0,
      });
}

Finder anywhere(Pane pane) =>
    find.byKey(ValueKey(pane.name), skipOffstage: false);

class Drag {
  new(this._tester, this.gesture);

  final WidgetTester _tester;
  final TestGesture gesture;
  Duration _time = Duration.zero;

  Future<void> move(List<Offset> steps) async {
    for (final step in steps) {
      _time += frame;
      await gesture.moveBy(step, timeStamp: _time);
      await _tester.pump(frame);
    }
  }

  Future<void> up() => gesture.up(timeStamp: _time);
}

List<Offset> steps(int count, Offset step) => List.filled(count, step);

class _Host extends StatefulWidget {
  const new({
    required this.initialPane,
    required this.hasSide,
    required this.onChatBuilt,
    required this.list,
  });

  final Pane initialPane;
  final bool hasSide;
  final VoidCallback? onChatBuilt;
  final Widget? list;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final PaneController controller = PaneController(vsync: this)
    ..show(widget.initialPane);
  double _listWidth = PaneLayout.minListWidth;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PanePager(
    controller: controller,
    listWidth: _listWidth,
    onListWidthChanged: (width) => setState(() => _listWidth = width),
    list: widget.list ?? const _Rows(key: ValueKey('list'), name: 'list'),
    chat: _Chat(key: const ValueKey('chat'), onBuilt: widget.onChatBuilt),
    side: widget.hasSide
        ? const _Rows(key: ValueKey('side'), name: 'side')
        : null,
  );
}

class _Rows extends StatelessWidget {
  const new({required this.name, super.key});

  final String name;

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: 100,
    itemExtent: 56,
    itemBuilder: (context, index) => Text('$name $index'),
  );
}

class _Chat extends StatelessWidget {
  const new({this.onBuilt, super.key});

  final VoidCallback? onBuilt;

  @override
  Widget build(BuildContext context) {
    onBuilt?.call();
    return const Column(
      children: [
        SidewaysGesture(
          child: SingleChildScrollView(
            key: ValueKey('code'),
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: 1500, height: 100, child: Placeholder()),
          ),
        ),
        SidewaysGesture(
          child: SingleChildScrollView(
            key: ValueKey('short code'),
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: 100, height: 60, child: Placeholder()),
          ),
        ),
        Expanded(child: _Rows(name: 'message')),
        TextField(),
      ],
    );
  }
}
