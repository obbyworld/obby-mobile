import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/server_news.dart';
import 'package:obby_mobile/app/shell/account_sheets.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:provider/provider.dart';

/// Offers a guest what the server has for them: an account for their nick, or
/// a login to it.
class NickStrip extends StatelessWidget {
  const new(this.session, this.news, {super.key});

  final Session session;
  final ServerNews news;

  static const _name = 'nick';

  /// Services refuse such a nick, and nobody chose it.
  static final _placeholder = RegExp(
    r'^(guest|user)\d+$',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final values = context.read<Startup>().values;
    final server = session.server;
    final dismissed = values.of(Setting.dismissedStrips, server: server);
    final unverified = values.of(Setting.unverifiedAccount, server: server);
    final ownNick = values.of(Setting.nick, server: server);
    final bouncerNetwork = values.of(Setting.bouncerNetwork, server: server);
    return ListenableBuilder(
      listenable: Listenable.merge([
        session.state,
        news.registeredNick,
        dismissed,
        unverified,
        bouncerNetwork,
      ]),
      builder: (context, _) {
        final l10n = L10n.of(context);
        final ClientState(:phase, me: LocalUser(:nick, :account)) =
            session.state.value;
        if (phase != ConnectionPhase.registered ||
            account != null ||
            bouncerNetwork.value.isNotEmpty ||
            dismissed.value.contains(_name)) {
          return const SizedBox.shrink();
        }
        void logIn() => openLogin(context, session);
        void register() => openRegistration(context, session);
        final canRegister = capabilityOf(session, registration) != null;
        // The server gave us another one while somebody has ours.
        final isOurs = session.fold(ownNick.value) == session.fold(nick);
        final isRegistered =
            session.fold(news.registeredNick.value) == session.fold(nick);
        final (
          text,
          action,
          onAction,
        ) = canRegister && unverified.value.isNotEmpty
            ? (l10n.accountCodeSent, l10n.accountEnterCode, register)
            : isRegistered
            ? (l10n.nickRegistered(shownName(nick)), l10n.loginLogIn, logIn)
            : canRegister && isOurs && !_placeholder.hasMatch(nick)
            ? (
                l10n.nickNotRegistered(shownName(nick)),
                l10n.accountRegister,
                register,
              )
            : capabilityOf(session, 'sasl') != null
            ? (l10n.nickLoggedOut, l10n.loginLogIn, logIn)
            : (null, null, null);
        return text == null
            ? const SizedBox.shrink()
            : ActionStrip(
                text,
                action: action,
                onAction: onAction,
                onDismiss: () => dismissed.value = [...dismissed.value, _name],
              );
      },
    );
  }
}
