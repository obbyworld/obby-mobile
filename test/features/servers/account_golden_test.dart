@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/net/sign_in.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/servers/account/login_sheet.dart';
import 'package:obby_mobile/features/servers/account/password_sheet.dart';
import 'package:obby_mobile/features/servers/account/register_sheet.dart';
import 'package:obby_mobile/features/servers/account/two_factor_sheet.dart';

import '../../app/golden_app.dart';
import '../../engine/connected_session.dart';
import 'sheet_pictures.dart';

/// The session answers in real time.
Future<void> _untilAnswered(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
}

List<TwoFactorUpdate> _twoFactor(TwoFactorRequest request) => switch (request) {
  TwoFactorRequestList() => const [
    TwoFactorUpdateCredential(id: '1', kind: .totp, name: 'phone', added: ''),
    TwoFactorUpdateCredential(
      id: '2',
      kind: .passkey,
      name: 'laptop',
      added: '',
    ),
  ],
  TwoFactorRequestStatus() => const [TwoFactorUpdateStatus(enabled: true)],
  TwoFactorRequestEnrolTotp() => const [
    TwoFactorUpdateChallenge(
      kind: .totp,
      data:
          '{"secret":"JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP","uri":"otpauth://totp/'
          'Fernwood:maya?secret=JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP&issuer=Fern"}',
    ),
  ],
  _ => const [],
};

void main() {
  setUpAll(loadFonts);

  compareSheet(
    'login',
    title: 'Log in',
    sheet: (tester) async {
      final (phone, session) = await connectedSession(tester);
      phone.values.of(Setting.account, server: 'one').value = 'maya';
      return LoginSheet(
        session: session,
        values: phone.values,
        secrets: phone.secrets,
        history: phone.disk.read,
        isSecure: true,
        onForgotPassword: (_) {},
        onSignIn: (_) => throw const SignInException(.unreachable),
      );
    },
  );

  compareSheet(
    'sign_in',
    title: 'Log in',
    sheet: (tester) async {
      final (phone, session) = await connectedSession(tester);
      phone.values.of(Setting.usesToken, server: 'one').value = true;
      phone.values.of(Setting.tokenIssuer, server: 'one').value =
          'https://id.fernwood.example/realms/tea';
      phone.values.of(Setting.tokenClientId, server: 'one').value = 'obby';
      return LoginSheet(
        session: session,
        values: phone.values,
        secrets: phone.secrets,
        history: phone.disk.read,
        isSecure: true,
        onForgotPassword: (_) {},
        onSignIn: (_) => throw const SignInException(.unreachable),
      );
    },
    before: (tester) async {
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
    },
  );

  compareSheet(
    'register',
    title: 'Register',
    sheet: (tester) async {
      final (phone, session) = await connectedSession(tester);
      return RegisterSheet(session: session, values: phone.values);
    },
    before: (tester) async {
      await tester.tap(find.text('Register').last);
      await tester.pumpAndSettle();
    },
  );

  compareSheet(
    'password',
    title: 'Change password',
    sheet: (tester) async =>
        PasswordSheet(session: (await connectedSession(tester)).$2),
  );

  compareSheet(
    'two_factor',
    title: 'Two-factor authentication',
    sheet: (tester) async => TwoFactorSheet(
      session: (await connectedSession(
        tester,
        onSend: (send) => [
          if (send case CommandManageTwoFactor(:final request))
            for (final update in _twoFactor(request))
              ObbyEventTwoFactor(update: update),
        ],
      )).$2,
    ),
    before: _untilAnswered,
  );

  compareSheet(
    'authenticator',
    title: 'Two-factor authentication',
    sheet: (tester) async => TwoFactorSheet(
      session: (await connectedSession(
        tester,
        onSend: (send) => [
          if (send case CommandManageTwoFactor(:final request))
            for (final update in _twoFactor(request))
              ObbyEventTwoFactor(update: update),
        ],
      )).$2,
    ),
    before: (tester) async {
      await _untilAnswered(tester);
      await tester.ensureVisible(find.text('Add authenticator app'));
      await tester.tap(find.text('Add authenticator app'));
      await _untilAnswered(tester);
    },
  );
}
