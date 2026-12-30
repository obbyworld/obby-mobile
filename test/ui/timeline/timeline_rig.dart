import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/timeline/timeline.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';

const phone = Size(400, 800);

@immutable
class Line {
  const new(this.id, this.time, {this.version = 0});

  final int id;
  final DateTime time;
  final int version;

  @override
  bool operator ==(Object other) =>
      other is Line && other.id == id && other.version == version;

  @override
  int get hashCode => Object.hash(id, version);
}

final start = DateTime(2026, 3, 2, 9);

DateTime timeOfLine(num id) =>
    start.add(Duration(seconds: (id * 97 * 60).round()));

Line line(int id, {int version = 0}) =>
    Line(id, timeOfLine(id), version: version);

List<Line> lines(int first, int last) => [
  for (var id = first; id <= last; id++) line(id),
];

/// Counts what the rows of a [Rig] cost.
class RowCounters {
  int builds = 0;
  int layouts = 0;
}

/// A host for a timeline of synthetic rows: short and long text, joins, and
/// images that can change their height later.
class Rig extends ChangeNotifier {
  new(this.tester, {required this.items, TimelineController? controller})
    : controller = controller ?? TimelineController();

  final WidgetTester tester;
  TimelineController controller;
  final RowCounters counters = RowCounters();
  final Map<int, ValueNotifier<double>> _images = {};

  List<Line> items;
  Size size = phone;
  double keyboard = 0;
  double textScale = 1;
  bool accessible = false;
  TextDirection direction = TextDirection.ltr;
  Brightness brightness = Brightness.dark;
  TimelinePageLoader? loadOlder;
  TimelinePageLoader? loadNewer;
  TimelineTargetLoader? loadAround;
  TimelineRange? range;
  Object? unreadId;
  Widget? beginning;
  Widget? jumpButtons;
  Widget Function(BuildContext context, Line line)? itemBuilder;

  ValueNotifier<double> imageOf(int id) =>
      _images[id] ??= ValueNotifier(120 + (id * 37) % 200);

  /// Pumps the current settings without any time passing.
  Future<void> show() => tester.pumpWidget(_build());

  Future<void> replace(List<Line> next) {
    items = next;
    return show();
  }

  /// Changes the items the way a host does, without pumping a frame.
  void give(List<Line> next) {
    items = next;
    notifyListeners();
  }

  void useView() {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Widget _build() => MediaQuery(
    data: MediaQueryData(
      size: size,
      textScaler: TextScaler.linear(textScale),
      accessibleNavigation: accessible,
    ),
    child: Localizations(
      locale: const Locale('en'),
      delegates: L10n.localizationsDelegates,
      child: Theme(
        data: obbyTheme(brightness),
        child: Directionality(
          textDirection: direction,
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => const SizedBox(),
            ),
            pages: [MaterialPage<void>(child: _buildPage())],
            onDidRemovePage: (_) {},
          ),
        ),
      ),
    ),
  );

  Widget _buildPage() => Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: size.width,
        height: size.height - keyboard,
        child: ListenableBuilder(
          listenable: this,
          builder: (_, _) => Timeline<Line>(
            controller: controller,
            items: items,
            idOf: idOf,
            timeOf: timeOf,
            itemBuilder: itemBuilder ?? buildLine,
            loadOlder: loadOlder,
            loadNewer: loadNewer,
            loadAround: loadAround,
            range: range,
            unreadId: unreadId,
            start: beginning,
            jumpButtons: jumpButtons,
          ),
        ),
      ),
    ),
  );

  static Object idOf(Line line) => line.id;
  static DateTime timeOf(Line line) => line.time;

  Widget buildLine(BuildContext context, Line line) {
    counters.builds++;
    return _CountLayouts(
      counters: counters,
      child: DefaultTextStyle.merge(
        // Real rows depend on the theme, which costs a build when they move.
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        child: LineBody(line, imageOf, key: ValueKey(line.id)),
      ),
    );
  }

  Finder row(int id) => find.byKey(ValueKey(id));

  /// The top of a row, or null when it is not laid out.
  double? topOf(int id) {
    final found = row(id);
    return found.evaluate().isEmpty ? null : tester.getTopLeft(found).dy;
  }

  double bottomOf(int id) => tester.getBottomLeft(row(id)).dy;

  double get height => size.height - keyboard;

  /// The rows on screen from top to bottom, read from the widgets.
  List<({int id, double top, double bottom})> visible() {
    final rows = [
      for (final element in find.byType(LineBody).evaluate())
        if (element.widget case LineBody(:final line))
          if (tester.getRect(find.byWidget(element.widget)) case final rect)
            if (rect.bottom > 0 && rect.top < height)
              (id: line.id, top: rect.top, bottom: rect.bottom),
    ]..sort((a, b) => a.top.compareTo(b.top));
    return rows;
  }

  /// The first row that starts in the upper half of the screen, or the one that
  /// fills that half.
  int readRow() {
    final rows = visible();
    return rows
        .firstWhere(
          (row) => row.top >= 0 && row.top <= height / 2,
          orElse: () => rows.first,
        )
        .id;
  }
}

/// Runs [body] and returns the errors that nothing in it caught.
Future<List<Object>> uncaughtIn(Future<void> Function() body) async {
  final errors = <Object>[];
  // An error cannot leave its zone on the future, so we carry a failed
  // expectation out by hand.
  final done = Completer<void>();
  runZonedGuarded(
    () => unawaited(body().then(done.complete, onError: done.completeError)),
    (error, _) => errors.add(error),
  );
  await done.future;
  return errors;
}

class LineBody extends StatefulWidget {
  const new(this.line, this.imageOf, {super.key});

  final Line line;
  final ValueNotifier<double> Function(int id) imageOf;

  @override
  State<LineBody> createState() => LineBodyState();
}

class LineBodyState extends State<LineBody> {
  /// Set by tests that check that a row keeps its state.
  int taps = 0;

  @override
  Widget build(BuildContext context) {
    final id = widget.line.id;
    final version = widget.line.version;
    return GestureDetector(
      onTap: () => taps++,
      child: switch (id % 11) {
        3 => ValueListenableBuilder(
          valueListenable: widget.imageOf(id),
          builder: (_, height, _) => SizedBox(height: height),
        ),
        5 => const SizedBox(height: 24, width: double.infinity),
        _ => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Text(
            'line $id ${'word ' * ((id * 7) % 40 + version * 30)}',
            style: const TextStyle(fontSize: 16, height: 1.25),
          ),
        ),
      },
    );
  }
}

class _CountLayouts extends SingleChildRenderObjectWidget {
  const new({required this.counters, super.child});

  final RowCounters counters;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCountLayouts(counters);
}

class _RenderCountLayouts extends RenderProxyBox {
  new(this.counters);

  final RowCounters counters;

  @override
  void performLayout() {
    counters.layouts++;
    super.performLayout();
  }
}
