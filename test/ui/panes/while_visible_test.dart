import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/ui/panes/while_visible.dart';

import 'pane_harness.dart';

void main() {
  late ValueNotifier<int> unread;
  late int builds;

  /// Opens the chat, and then something happens that the hidden list shows.
  Future<void> open(WidgetTester tester) async {
    unread = ValueNotifier(0);
    addTearDown(unread.dispose);
    builds = 0;
    await tester.pumpPanes(
      hasSide: false,
      list: ListenableBuilder(
        listenable: unread,
        builder: (context, _) => WhileVisible(
          builder: (_) {
            builds++;
            return Text('${unread.value} unread');
          },
        ),
      ),
    );
    final before = builds;
    for (var i = 0; i < 3; i++) {
      unread.value++;
      await tester.pump();
    }
    expect(builds, before);
    expect(find.text('3 unread'), findsNothing);
  }

  testWidgets('the first frame of a slow swipe back is up to date', (
    tester,
  ) async {
    await open(tester);
    final drag = await tester.dragPanes(const Offset(100, 500), const [
      Offset(slop, 0),
    ]);
    expect(find.text('3 unread'), findsNothing);
    await drag.move(const [Offset(1, 0)]);
    expect(find.text('3 unread'), findsOneWidget);
    unread.value++;
    await tester.pump();
    expect(find.text('4 unread'), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the first frame of a system back is up to date', (tester) async {
    await open(tester);
    await tester.systemBackTo(0, start: true);
    await tester.systemBackTo(0.01);
    await tester.pump();
    expect(find.text('3 unread'), findsOneWidget);
    await tester.systemBack('cancelBackGesture');
    await tester.pumpAndSettle();
  });

  testWidgets('the first frame of a docked list is up to date', (tester) async {
    await open(tester);
    tester.resize(const Size(1280, 800));
    await tester.pump();
    expect(find.text('3 unread'), findsOneWidget);
  });
}
