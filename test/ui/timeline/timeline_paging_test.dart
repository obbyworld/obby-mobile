import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';

import 'timeline_rig.dart';

const _still = 0.01;

/// Answers the requests of a timeline by hand.
class Pages {
  final List<Completer<TimelinePage>> requests = [];

  Future<TimelinePage> load() {
    requests.add(Completer());
    return requests.last.future;
  }

  bool get isWaiting => requests.isNotEmpty && !requests.last.isCompleted;
}

void main() {
  Future<void> scrollToTop(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 50000));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('one page is asked for at a time, near the edge only', (
    tester,
  ) async {
    final pages = Pages();
    final rig = Rig(tester, items: lines(0, 300))
      ..loadOlder = pages.load
      ..useView();
    await rig.show();
    await tester.pump();
    expect(pages.requests, isEmpty);

    await scrollToTop(tester);
    await tester.pump();
    expect(pages.requests, hasLength(1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    final read = rig.readRow();
    final before = rig.topOf(read)!;
    await rig.replace(lines(-100, 300));
    pages.requests.single.complete(TimelinePage.loaded);
    await tester.pump();
    await tester.pump();
    expect(rig.topOf(read), closeTo(before, _still));
    expect(pages.requests, hasLength(1));

    await scrollToTop(tester);
    expect(pages.requests, hasLength(2));
  });

  testWidgets('a page with nothing to show asks for the next one', (
    tester,
  ) async {
    final pages = Pages();
    final rig = Rig(tester, items: lines(0, 3))
      ..loadOlder = pages.load
      ..useView();
    await rig.show();
    await tester.pump();
    for (var page = 1; page < 5; page++) {
      expect(pages.requests, hasLength(page));
      pages.requests.last.complete(TimelinePage.loaded);
      await tester.pump();
      await tester.pump();
    }
  });

  testWidgets('an empty page is the start of the history', (tester) async {
    final pages = Pages();
    final rig = Rig(tester, items: lines(0, 300))
      ..loadOlder = pages.load
      ..beginning = const Text('the beginning')
      ..useView();
    await rig.show();
    await scrollToTop(tester);
    final read = rig.readRow();
    final before = rig.topOf(read)!;
    pages.requests.single.complete(TimelinePage.empty);
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(rig.topOf(read), closeTo(before, _still), reason: '$frame');
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await scrollToTop(tester);
    expect(find.text('the beginning'), findsOneWidget);
    await rig.replace(lines(0, 301));
    await tester.pump();
    expect(pages.requests, hasLength(1));
  });

  testWidgets('a failed page waits for a tap on retry', (tester) async {
    final pages = Pages();
    final rig = Rig(tester, items: lines(0, 300))
      ..loadOlder = pages.load
      ..useView();
    await rig.show();
    await scrollToTop(tester);
    final read = rig.readRow();
    final before = rig.topOf(read)!;
    pages.requests.single.complete(TimelinePage.failed);
    await tester.pump();
    await tester.pump();
    expect(rig.topOf(read), closeTo(before, _still));
    await tester.pump(const Duration(seconds: 30));
    expect(pages.requests, hasLength(1));

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(pages.requests, hasLength(2));
    expect(pages.isWaiting, isTrue);
  });

  testWidgets(
    'a loader that throws ends as failed, and the error is reported',
    (tester) async {
      final rig = Rig(tester, items: lines(0, 3))
        ..useView()
        ..loadOlder = () async {
          await tester.binding.delayed(Duration.zero);
          throw const FormatException('broken page');
        };
      final errors = <Object>[];
      await runZonedGuarded(() async {
        await rig.show();
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
      }, (error, _) => errors.add(error));
      expect(errors, [isFormatException]);
      expect(find.text('Retry'), findsOneWidget);
    },
  );

  testWidgets('the answer for a replaced window is not taken for the new one', (
    tester,
  ) async {
    final pages = Pages();
    final rig = Rig(tester, items: lines(1000, 1003))
      ..loadOlder = pages.load
      ..useView();
    await rig.show();
    await tester.pump();
    expect(pages.requests, hasLength(1));
    await rig.replace(lines(0, 3));
    await tester.pump();
    expect(pages.requests, hasLength(2));
    pages.requests.first.complete(TimelinePage.empty);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('newer pages lead a window back to the present', (tester) async {
    final pages = Pages();
    final rig =
        Rig(
            tester,
            items: lines(80, 120),
            controller: TimelineController(
              position: const TimelinePosition(100, 0.2),
            ),
          )
          ..loadNewer = pages.load
          ..useView();
    await rig.show();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -9000));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(pages.requests, hasLength(1));
    final read = rig.readRow();
    final before = rig.topOf(read)!;
    await rig.replace(lines(80, 220));
    pages.requests.single.complete(TimelinePage.loaded);
    await tester.pump();
    expect(rig.topOf(read), closeTo(before, _still));
    expect(rig.controller.intent, TimelineIntent.free);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -90000));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(pages.requests, hasLength(2));
    pages.requests.last.complete(TimelinePage.empty);
    await tester.pumpAndSettle();
    expect(rig.controller.intent, TimelineIntent.following);
    await rig.replace(lines(80, 221));
    expect(rig.bottomOf(221), closeTo(phone.height - 8, _still));
  });
}
