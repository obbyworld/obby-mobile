import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/net/sign_in.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/features/servers/account/login_sheet.dart';
import 'package:obby_mobile/features/servers/account/password_sheet.dart';
import 'package:obby_mobile/features/servers/account/register_sheet.dart';
import 'package:obby_mobile/features/servers/account/two_factor_sheet.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:provider/provider.dart';

/// Says whether the server let the reader in. The key store and the history are
/// open once there is a [session].
Future<bool> openLogin(BuildContext context, Session session) async {
  final Startup(:values, :secrets, :history, :gate) = context.read<Startup>();
  final isLoggedIn = await showObbySheet<bool>(
    context,
    title: L10n.of(context).loginLogIn,
    child: LoginSheet(
      session: session,
      values: values,
      secrets: secrets!,
      history: history!,
      isSecure: Endpoint.of(
        values,
        session.server,
        now: DateTime.now(),
      ).isSecure,
      onForgotPassword: (account) =>
          _openForgotPassword(context, session, account),
      onSignIn: (provider) => signInAt(provider, network: gate.network),
    ),
  );
  return isLoggedIn ?? false;
}

void openRegistration(BuildContext context, Session session) => _open(
  context,
  L10n.of(context).accountRegister,
  RegisterSheet(session: session, values: context.read<Startup>().values),
);

void openChangePassword(BuildContext context, Session session) => _open(
  context,
  L10n.of(context).accountChangePassword,
  PasswordSheet(session: session),
);

void openTwoFactor(BuildContext context, Session session) => _open(
  context,
  L10n.of(context).twoFactorTitle,
  TwoFactorSheet(session: session),
);

void _openForgotPassword(
  BuildContext context,
  Session session,
  String account,
) {
  if (!context.mounted) return;
  _open(
    context,
    L10n.of(context).accountForgot,
    PasswordSheet(
      session: session,
      account: account,
      onReset: (account, password) =>
          session.logIn(account: account, password: password),
    ),
  );
}

void _open(BuildContext context, String title, Widget sheet) =>
    unawaited(showObbySheet<void>(context, title: title, child: sheet));
