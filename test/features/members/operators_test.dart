import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/members/operators/bot_list.dart';
import 'package:obby_mobile/features/members/operators/operator_sheet.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';

import 'members_fixture.dart';
import 'moderation_fixture.dart';
import 'operators_fixture.dart';

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await settle(tester);
}

void main() {
  testWidgets('logs in as an operator, and says why it did not work', (
    tester,
  ) async {
    final server = await Bots.start(tester, isSecure: true);
    await openSheet(
      tester,
      (context) => showOperatorSheet(context, server.session),
    );
    final logIn = find.widgetWithText(FilledButton, 'Log in');
    await tester.tap(logIn);
    await settle(tester);
    expect(find.text('Enter the operator name'), findsOneWidget);
    expect(server.sent, isEmpty);

    await tester.enterText(find.byType(NetworkField), 'admin');
    await tester.enterText(find.byType(PasswordField), 'a secret');
    server.refusal = const SendFailureRefused(
      code: '464',
      text: 'Password mismatch',
    );
    await tester.tap(logIn);
    await settle(tester);
    expect(find.text('The server refused: Password mismatch'), findsOneWidget);

    expect(find.text('a secret'), findsNothing);

    server.refusal = null;
    await tester.enterText(find.byType(PasswordField), 'a secret');
    await tester.tap(logIn);
    await settle(tester);
    expect(find.byType(PasswordField), findsNothing);
    final CommandLogInAsOperator(:name, :password) =
        server.sent.last as CommandLogInAsOperator;
    expect((name, password), ('admin', 'a secret'));
  });

  testWidgets('no password manager is asked to keep the password', (
    tester,
  ) async {
    final server = await Bots.start(tester, isSecure: true);
    await openSheet(
      tester,
      (context) => showOperatorSheet(context, server.session),
    );
    final field = find.descendant(
      of: find.byType(PasswordField),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(field).autofillHints, isNull);
  });

  testWidgets('takes no operator password over an open link', (tester) async {
    final server = await Bots.start(tester);
    await openSheet(
      tester,
      (context) => showOperatorSheet(context, server.session),
    );
    expect(find.textContaining('Encrypt the connection first'), findsOneWidget);
    expect(find.byType(PasswordField), findsNothing);
  });

  testWidgets('a bot leads to its profile, and not to what operators do', (
    tester,
  ) async {
    final server = await Bots.start(tester, isOperator: false);
    final opened = <String>[];
    await openSheet(
      tester,
      (context) => showBotList(context, server.session, opened.add),
    );
    await _tap(tester, 'weather');
    expect(opened, ['weather']);
    expect(find.text('Bots'), findsNothing);
  });

  testWidgets('an operator approves, suspends and deletes a bot', (
    tester,
  ) async {
    final server = await Bots.start(tester);
    await openSheet(
      tester,
      (context) => showBotList(context, server.session, (_) {}),
    );
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Suspended'), findsOneWidget);
    expect(find.text('former'), findsNothing);

    await _tap(tester, 'helper');
    expect(find.text('Suspend'), findsNothing);
    await _tap(tester, 'Approve');
    expect(find.text('Approve'), findsNothing);
    await _tap(tester, 'Suspend');
    await _tap(tester, 'Unsuspend');
    expect(find.text('Suspend'), findsOneWidget);
    expect(server.changes, [
      ('helper', BotChange.approve),
      ('helper', BotChange.suspend),
      ('helper', BotChange.unsuspend),
    ]);

    await _tap(tester, 'Delete bot');
    expect(find.text('Delete bot helper?'), findsOneWidget);
    await _tap(tester, 'Cancel');
    expect(server.changes, hasLength(3));

    server.refusal = const SendFailureRefused(
      code: 'NOTICE',
      text: 'No such bot: helper',
    );
    await _tap(tester, 'Delete bot');
    await _tap(tester, 'Delete bot');
    expect(
      find.text('The server refused: No such bot: helper'),
      findsOneWidget,
    );

    server.refusal = null;
    await _tap(tester, 'Delete bot');
    await _tap(tester, 'Delete bot');
    expect(server.changes.last, ('helper', BotChange.delete));
    expect(find.text('helper'), findsNothing);
    expect(find.text('weather'), findsOneWidget);
  });

  testWidgets('a bot of the config changes only there', (tester) async {
    final server = await Bots.start(tester);
    final opened = <String>[];
    await openSheet(
      tester,
      (context) => showBotList(context, server.session, opened.add),
    );
    await _tap(tester, 'weather');
    expect(find.textContaining('Config-defined bot'), findsOneWidget);
    expect(find.text('Suspend'), findsNothing);
    expect(find.text('Delete bot'), findsNothing);
    await _tap(tester, 'View profile');
    expect(opened, ['weather']);
    expect(find.text('Bots'), findsNothing);
  });
}
