@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';
import 'package:obby_mobile/features/servers/account/login_sheet.dart';
import 'package:obby_mobile/features/servers/account/password_sheet.dart';
import 'package:obby_mobile/features/servers/account/register_sheet.dart';
import 'package:obby_mobile/features/servers/account/two_factor_sheet.dart';

import '../../app/golden_app.dart';
import '../../engine/engine_fixture.dart';
import 'sheet_pictures.dart';

const _state = ClientState(
  phase: ConnectionPhase.registered,
  can: Abilities(reply: false, react: false, unreact: false, delete: false),
  me: LocalUser(nick: 'maya', modes: '', metadata: {}),
  caps: [
    Capability(name: 'draft/account-registration', value: 'email-required'),
  ],
  isupport: {},
  commands: [],
  bots: [],
  watched: [],
  services: Services(openFileHosts: [], tokenServices: {}),
);

/// A session that is connected without a worker, and says [answer] to a
/// request about the second factor.
Future<(Phone, Session)> _connected(
  WidgetTester tester, {
  List<TwoFactorUpdate> Function(TwoFactorRequest request)? answer,
}) async {
  final phone = await Phone.start()
    ..addServer('one', port: 1, nick: 'maya');
  late final Session session;
  late int engine;
  session = Session(
    'one',
    (call) {
      switch (call) {
        case SetUp():
          engine = call.engine;
        case Read<ClientState>(:final answer):
          answer.send(_state);
        case Read(:final answer):
          answer.send(null);
        case Send(command: CommandManageTwoFactor(:final request)):
          session.handle(
            Happened(engine, [
              for (final update in answer!(request))
                ObbyEventTwoFactor(update: update),
            ]),
          );
        case Send() ||
            Connect() ||
            Ask() ||
            Remove() ||
            CheckLinks() ||
            KeepHistory():
      }
    },
    values: phone.values,
    secrets: phone.secrets,
    disk: phone.disk,
    memory: phone.memory,
  );
  session.setUp();
  while (session.state.value.phase != ConnectionPhase.registered) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await tester.pump();
  }
  return (phone, session);
}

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
      final (phone, session) = await _connected(tester);
      phone.values.of(Setting.account, server: 'one').value = 'maya';
      return LoginSheet(
        session: session,
        values: phone.values,
        secrets: phone.secrets,
        history: phone.disk.read,
        isSecure: true,
        onForgotPassword: (_) {},
      );
    },
  );

  compareSheet(
    'register',
    title: 'Register',
    sheet: (tester) async {
      final (phone, session) = await _connected(tester);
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
        PasswordSheet(session: (await _connected(tester)).$2),
  );

  compareSheet(
    'two_factor',
    title: 'Two-factor authentication',
    sheet: (tester) async => TwoFactorSheet(
      session: (await _connected(tester, answer: _twoFactor)).$2,
    ),
    before: _untilAnswered,
  );

  compareSheet(
    'authenticator',
    title: 'Two-factor authentication',
    sheet: (tester) async => TwoFactorSheet(
      session: (await _connected(tester, answer: _twoFactor)).$2,
    ),
    before: (tester) async {
      await _untilAnswered(tester);
      await tester.ensureVisible(find.text('Add authenticator app'));
      await tester.tap(find.text('Add authenticator app'));
      await _untilAnswered(tester);
    },
  );
}
