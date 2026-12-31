import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/members/member_row.dart';

import 'member_list_fixture.dart';
import 'people.dart';

void main() {
  testWidgets('builds only what it shows of 20,000 people', (tester) async {
    final people = [
      for (var i = 0; i < 20000; i++)
        member(person('nick${'$i'.padLeft(5, '0')}'), i == 19999 ? '@' : ''),
    ];
    var reads = 0;
    final server = await serverWith(tester, people, onRead: () => reads++);
    await openMembers(tester, server.session);
    expect(find.text('Op  1'), findsOneWidget);
    expect(find.text('Members  19999'), findsOneWidget);
    expect(tester.widgetList(find.byType(MemberRow)).length, lessThan(40));

    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ),
    );
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('nick19998').hitTestable(), findsOneWidget);
    expect(find.text('Members  19999'), findsOneWidget);

    server.change(
      const ModelChangeMemberLeft(channel: '#tea', nick: 'nick19998'),
    );
    await settle(tester);
    expect(find.text('nick19998'), findsNothing);
    expect(reads, 1);
  });

  testWidgets('searches, and shows everybody again', (tester) async {
    await openMembers(tester, (await serverWith(tester, somePeople)).session);
    await tester.enterText(find.byType(TextField), 'maya');
    await tester.pump();
    expect(find.byType(MemberRow), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nobody');
    await tester.pump();
    expect(find.byType(MemberRow), findsNothing);
    expect(find.textContaining('No members match'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.byType(MemberRow).evaluate().length, greaterThan(5));
  });

  testWidgets('nobody can hide their nick', (tester) async {
    final semantics = tester.ensureSemantics();
    final picked = <String>[];
    await openMembers(
      tester,
      (await serverWith(tester, somePeople)).session,
      onPerson: picked.add,
    );
    expect(find.textContaining('evil ·'), findsNothing);
    expect(find.text('evil'), findsOneWidget);
    expect(find.textContaining('evil2'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('ada').first),
      isSemantics(
        label: 'ada\nLunch, back at 2\nAway',
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        isFocusable: true,
        hasFocusAction: true,
        hasEnabledState: false,
      ),
    );
    await tester.tap(find.text('Marie-Theres Freifrau von Hohenstein'));
    expect(picked, ['bookworm']);
    semantics.dispose();
  });
}
