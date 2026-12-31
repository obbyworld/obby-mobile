import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/server_news.dart';
import 'package:obby_mobile/app/shell/account_sheets.dart';
import 'package:obby_mobile/app/shell/edit_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/features/servers/account/login_failure.dart';
import 'package:obby_mobile/features/servers/certificate_check.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:provider/provider.dart';

/// Says why a server is not connected, with the action that helps.
class ProblemStrip extends StatelessWidget {
  const new(this.session, this.news, this.shell, {super.key});

  final Session session;
  final ServerNews news;
  final ShellState shell;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      session.problem,
      news.hiddenProblem,
      session.isPasswordUnsaved,
    ]),
    builder: (context, _) {
      final l10n = L10n.of(context);
      final problem = session.problem.value;
      if (problem == null && session.isPasswordUnsaved.value) {
        return ActionStrip(
          l10n.accountPasswordUnsaved,
          action: l10n.startTryAgain,
          onAction: session.savePasswordAgain,
        );
      }
      if (problem == null || identical(problem, news.hiddenProblem.value)) {
        return const SizedBox.shrink();
      }
      void hide() => news.hiddenProblem.value = problem;
      return switch (problem) {
        Unreachable() => AfterWait(
          wait: const Duration(seconds: 4),
          child: AfterWait(
            wait: const Duration(seconds: 10),
            before: ActionStrip(
              l10n.problemUnreachable,
              action: l10n.channelsReconnect,
              onAction: session.connect,
              onDismiss: hide,
            ),
            child: ActionStrip(
              l10n.problemKeepsFailing,
              action: l10n.problemEdit,
              onAction: () => editServer(context, session),
              onDismiss: hide,
            ),
          ),
        ),
        BadAddress() => ActionStrip(
          l10n.problemBadAddress,
          action: l10n.problemEdit,
          onAction: () => editServer(context, session),
          onDismiss: hide,
        ),
        UntrustedCertificate() => ActionStrip(
          _hasChanged(context, problem)
              ? l10n.problemCertificateChanged
              : l10n.problemCertificateUnknown,
          action: l10n.certificateCheck,
          onAction: () => _check(context, problem),
        ),
        PasswordMissing(reason: SecretProblem.unavailable) => ActionStrip(
          l10n.channelsPasswordUnreadable,
          action: l10n.startTryAgain,
          onAction: session.connect,
        ),
        PasswordMissing(reason: SecretProblem.lost) => ActionStrip(
          l10n.problemPasswordLost,
          action: l10n.loginLogIn,
          onAction: () => openLogin(context, session),
        ),
        NetworkGone() => ActionStrip(
          l10n.problemNetworkGone,
          action: l10n.bouncerRemove,
          onAction: () => removeServer(context, shell, session),
          onDismiss: hide,
        ),
        LoginStepNeeded() => ActionStrip(
          l10n.problemCodeNeeded,
          action: l10n.accountEnterCode,
          onAction: () => openLogin(context, session),
        ),
        LoginFailed(:final reason) => ActionStrip(
          loginFailure(l10n, reason, usesToken: session.usesToken),
          action: l10n.loginAgain,
          onAction: reason == SaslFailure.aborted
              ? session.connect
              : () => openLogin(context, session),
        ),
      };
    },
  );

  Endpoint _endpoint(BuildContext context) => Endpoint.of(
    context.read<Startup>().values,
    session.server,
    now: DateTime.now(),
  );

  /// Whether the reader trusted another certificate at this address.
  bool _hasChanged(BuildContext context, UntrustedCertificate certificate) {
    final endpoint = _endpoint(context);
    return endpoint.acceptedCertificate.isNotEmpty &&
        endpoint.acceptedCertificate.startsWith(endpoint.certificateId(''));
  }

  void _check(BuildContext context, UntrustedCertificate certificate) {
    unawaited(
      showObbySheet<void>(
        context,
        title: L10n.of(context).certificateCheck,
        child: CertificateCheck(
          certificate,
          host: shownName(_endpoint(context).host),
          hasChanged: _hasChanged(context, certificate),
          onTrust: () => session.accept(certificate),
        ),
      ),
    );
  }
}
