import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/net/sign_in.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/login_sheet.dart';
import 'package:obby_mobile/features/servers/account/register_sheet.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../engine/connected_session.dart';
import '../../engine/engine_fixture.dart';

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

  testWidgets('Enter after the password logs in', (tester) async {
    final (phone, session) = (await tester.runAsync(
      () => connectedSession(tester),
    ))!;
    await show(
      tester,
      LoginSheet(
        session: session,
        values: phone.values,
        secrets: phone.secrets,
        history: phone.disk.read,
        isSecure: true,
        onForgotPassword: (_) {},
        onSignIn: (_) => fail('nobody asked'),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Account name'),
      'maya',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'correct horse',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log in'))
          .onPressed,
      isNull,
    );
  });

  group('a sign-in with a provider', () {
    Future<(Phone, Session)> open(
      WidgetTester tester, {
      required String sasl,
      Future<Secret> Function(SignInProvider provider)? onSignIn,
    }) async {
      final (phone, session) = (await tester.runAsync(
        () => connectedSession(tester, sasl: sasl),
      ))!;
      await show(
        tester,
        LoginSheet(
          session: session,
          values: phone.values,
          secrets: phone.secrets,
          history: phone.disk.read,
          isSecure: true,
          onForgotPassword: (_) {},
          onSignIn: onSignIn ?? (_) => fail('nobody asked'),
        ),
      );
      return (phone, session);
    }

    testWidgets('is offered only where the server takes a token', (
      tester,
    ) async {
      final entry = find.text('Sign in with a provider');
      await open(tester, sasl: 'PLAIN,SCRAM-SHA-256');
      expect(entry, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await open(tester, sasl: 'PLAIN,IRCV3BEARER');
      expect(entry, findsOneWidget);
    });

    testWidgets('says what went wrong and uses the token once it has one', (
      tester,
    ) async {
      SignInFailure? failure = .unreachable;
      final asked = <SignInProvider>[];
      final (phone, session) = await open(
        tester,
        sasl: 'IRCV3BEARER',
        onSignIn: (provider) async {
          asked.add(provider);
          if (failure case final failure?) throw SignInException(failure);
          return const Secret('t0ken');
        },
      );
      await tester.tap(find.text('Sign in with a provider'));
      await tester.pump();
      final signIn = find.widgetWithText(FilledButton, 'Sign in');
      Future<void> submit() async {
        await tester.ensureVisible(signIn);
        await tester.tap(signIn);
        await tester.runAsync(pumpEventQueue);
        await tester.pump();
      }

      await submit();
      expect(
        find.text('Enter an address like https://id.example.org'),
        findsOneWidget,
      );
      expect(find.text('Client ID is required'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Issuer URL'),
        'https://id.example.test',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Client ID'),
        'obby',
      );
      await submit();
      expect(
        find.text(
          'Could not reach the provider. Check the address and try again',
        ),
        findsOneWidget,
      );
      expect(session.usesToken, isFalse);
      failure = null;
      await submit();
      expect(asked.last, (
        issuer: 'https://id.example.test',
        clientId: 'obby',
        scopes: 'openid',
        isOpaque: false,
      ));
      expect(session.usesToken, isTrue);
      expect(
        phone.values.of(Setting.tokenClientId, server: 'one').value,
        isEmpty,
        reason: 'the server did not take the token yet',
      );
      expect(phone.values.of(Setting.usesToken, server: 'one').value, isFalse);
      // The session still saves and connects, and does so in this zone.
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(pumpEventQueue);
        await tester.pump();
      }
    });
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
