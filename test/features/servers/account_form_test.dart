import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/servers/account/register_sheet.dart';
import 'package:obby_mobile/features/servers/form_fields.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../engine/connected_session.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget form) => tester.pumpWidget(
    MaterialApp(
      theme: obbyTheme(Brightness.dark),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: form)),
    ),
  );

  testWidgets('a late answer never counts for the next request', (
    tester,
  ) async {
    final sent = <Command>[];
    final (phone, session) = (await tester.runAsync(
      () => connectedSession(
        tester,
        onSend: (command) {
          sent.add(command);
          return const [];
        },
      ),
    ))!;
    await show(tester, RegisterSheet(session: session, values: phone.values));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'maya@example.org',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'correct horse',
    );
    final register = find.widgetWithText(FilledButton, 'Register');
    await tester.tap(register);
    await tester.runAsync(pumpEventQueue);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(sent.whereType<CommandRegister>(), hasLength(1));
    expect(find.text('The server did not answer. Try again'), findsOneWidget);

    await tester.tap(register);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    // It waits for a new connection, where no old answer can come.
    expect(sent.whereType<CommandRegister>(), hasLength(1));
    expect(session.awaitsAnswer, isTrue);
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('the keyboard neither changes nor learns a visible password', (
    tester,
  ) async {
    final told = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      privacyChannel,
      (call) async => told.add(call.arguments),
    );
    await show(
      tester,
      PasswordField(TextEditingController(), label: 'Password'),
    );
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.obscureText, isFalse);
    expect(field.smartDashesType, SmartDashesType.disabled);
    expect(field.smartQuotesType, SmartQuotesType.disabled);
    expect(field.enableIMEPersonalizedLearning, isFalse);
    expect(told, [true]);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(told, [true, false]);
  });
}
