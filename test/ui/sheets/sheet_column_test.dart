import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

void main() {
  late TextEditingController name;
  late TextEditingController password;
  var submits = 0;
  setUp(() {
    name = TextEditingController();
    password = TextEditingController();
    submits = 0;
  });
  tearDown(() {
    name.dispose();
    password.dispose();
  });

  Future<void> show(
    WidgetTester tester, {
    bool isWaiting = false,
    bool isDanger = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: obbyTheme(Brightness.dark),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Scaffold(
        body: SheetColumn(
          action: 'Log in',
          isWaiting: isWaiting,
          isDanger: isDanger,
          failure: null,
          onSubmit: () => submits++,
          children: [
            NetworkField(
              name,
              label: 'Name',
              validator: (name) => name!.isEmpty ? 'Enter a name' : null,
            ),
            PasswordField(password, label: 'Password'),
          ],
        ),
      ),
    ),
  );

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  bool hasFocus(WidgetTester tester, String label) => tester
      .state<EditableTextState>(
        find.descendant(of: field(label), matching: find.byType(EditableText)),
      )
      .widget
      .focusNode
      .hasFocus;

  /// Presses the key at the corner of the keyboard.
  Future<void> pressEnter(WidgetTester tester) async {
    final action = tester.testTextInput.setClientArgs!['inputAction'] as String;
    await tester.testTextInput.receiveAction(
      TextInputAction.values.byName(action.split('.').last),
    );
    await tester.pump();
  }

  testWidgets('Enter goes to the next field, and submits from the last', (
    tester,
  ) async {
    await show(tester);
    await tester.enterText(field('Name'), 'maya');
    await pressEnter(tester);
    expect(submits, 0);
    expect(hasFocus(tester, 'Password'), isTrue);
    await tester.enterText(field('Password'), 'open sesame');
    await pressEnter(tester);
    expect(submits, 1);
  });

  for (final (how, submit) in [
    ('Enter', pressEnter),
    (
      'the button',
      (WidgetTester tester) async {
        await tester.tap(find.byType(FilledButton));
        await tester.pump();
      },
    ),
  ]) {
    testWidgets('$how leads to the first field with a problem', (tester) async {
      await show(tester);
      await tester.enterText(field('Password'), 'open sesame');
      await submit(tester);
      expect(submits, 0);
      expect(find.text('Enter a name'), findsOne);
      expect(hasFocus(tester, 'Name'), isTrue);

      await tester.enterText(field('Name'), 'maya');
      await tester.enterText(field('Password'), '');
      await submit(tester);
      expect(submits, 0);
      expect(hasFocus(tester, 'Password'), isTrue);
    });
  }

  for (final (what, isWaiting, isDanger) in [
    ('while the form waits', true, false),
    ('where the button hurts somebody', false, true),
  ]) {
    testWidgets('Enter submits nothing $what', (tester) async {
      await show(tester, isWaiting: isWaiting, isDanger: isDanger);
      await tester.enterText(field('Name'), 'maya');
      await tester.enterText(field('Password'), 'open sesame');
      await pressEnter(tester);
      expect(submits, 0);
    });
  }
}
