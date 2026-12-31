import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/server_news.dart';
import 'package:obby_mobile/app/shell/account_sheets.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/transport/login.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:provider/provider.dart';

/// Joins them now, or once the server lets us in.
Future<void> joinChannels(Session session, List<String> channels) async {
  await _untilLetIn(session.state);
  for (final channel in channels) {
    session.send(CommandJoin(channel: channel));
  }
}

/// The state follows a moment after the event, so we never wait for the event.
Future<void> _untilLetIn(ValueListenable<ClientState> state) {
  final isLetIn = Completer<void>();
  void check() {
    if (state.value.phase != ConnectionPhase.registered) return;
    state.removeListener(check);
    isLetIn.complete();
  }

  state.addListener(check);
  check();
  return isLetIn.future;
}

/// Shows a channel and joins it. Servers ignore a join of a channel we are in,
/// and we may still be on the way out of this one.
void openChannel(ShellState shell, Session session, String channel) {
  unawaited(joinChannels(session, [channel]));
  shell.openChat(server: session.server, chat: channel);
}

bool isJoined(Session session, String channel) {
  final id = session.fold(channel);
  return session.targets.value.any((it) => session.fold(it.name) == id);
}

const _needsKey = '475';
const _needsAccount = '477';

String _textOf(L10n l10n, PartedRefused refusal) => switch (refusal.code) {
  _needsKey => l10n.joinNeedsKey,
  _needsAccount => l10n.joinNeedsAccount,
  '471' => l10n.joinFull,
  '473' => l10n.joinInviteOnly,
  '474' => l10n.joinBanned,
  _ => l10n.accountRefused(shownName(refusal.text)),
};

/// Above a chat that the server did not let us into.
class RefusedStrip extends StatelessWidget {
  const new(
    this.session,
    this.news, {
    required this.channel,
    required this.onOpen,
    super.key,
  });

  final Session session;
  final ServerNews news;
  final String channel;

  /// Shows the channel that the server put us in for this one.
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([news.refusals, session.state]),
    builder: (context, _) {
      final refusal = news.refusals.value[session.fold(channel)];
      if (refusal == null) return const SizedBox.shrink();
      final l10n = L10n.of(context);
      if (refusal.forwardedTo case final other?) {
        return ActionStrip(
          l10n.joinForwarded(shownName(other)),
          action: l10n.joinOpenForwarded,
          onAction: () => onOpen(other),
        );
      }
      final needsLogin =
          refusal.code == _needsAccount &&
          session.state.value.me.account == null;
      final (action, onAction) = switch (refusal.code) {
        _needsKey => (l10n.joinEnterKey, () => _askForKey(context)),
        _ when needsLogin => (
          l10n.loginLogIn,
          () => unawaited(_logInAndJoin(context)),
        ),
        _ => (l10n.startTryAgain, _join),
      };
      return ActionStrip(
        refusal.code == _needsAccount && !needsLogin
            ? l10n.accountRefused(shownName(refusal.text))
            : _textOf(l10n, refusal),
        action: action,
        onAction: onAction,
      );
    },
  );

  void _join() => session.send(CommandJoin(channel: channel));

  Future<void> _logInAndJoin(BuildContext context) async {
    final values = context.read<Startup>().values;
    if (!await openLogin(context, session)) return;
    // A login with a token connects once more, and then joins what is saved.
    addChannel(values, session.server, channel, fold: session.fold);
    _join();
  }

  void _askForKey(BuildContext context) => unawaited(
    showObbySheet<void>(
      context,
      title: L10n.of(context).joinTitle(shownName(channel)),
      child: _KeyForm(session, channel),
    ),
  );
}

class _KeyForm extends StatefulWidget {
  const new(this.session, this.channel);

  final Session session;
  final String channel;

  @override
  State<_KeyForm> createState() => _KeyFormState();
}

class _KeyFormState extends State<_KeyForm> with SheetForm, AccountRequests {
  final _key = TextEditingController();

  @override
  Session get session => widget.session;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  bool _isOurs(String channel) =>
      session.fold(channel) == session.fold(widget.channel);

  Future<void> _join() async {
    final values = context.read<Startup>().values;
    final server = session.server;
    if (!maySendSecrets(values, server)) {
      if (!await askToSendPlain(context)) return;
      values.of(Setting.allowsPlainText, server: server).value = true;
    }
    if (!mounted) return;
    final answer = await ask(
      CommandJoin(channel: widget.channel, key: _key.text),
      (event) => switch (event) {
        ObbyEventModelChanged(
          change: ModelChangeChannelJoined(:final channel) ||
              ModelChangeChannelParted(:final channel),
        ) =>
          _isOurs(channel),
        _ => false,
      },
    );
    if (!mounted) return;
    switch (answer) {
      case ObbyEventModelChanged(
        change: ModelChangeChannelParted(why: final PartedRefused refusal),
      ):
        final l10n = L10n.of(context);
        setState(
          () => failure = refusal.code == _needsKey
              ? l10n.joinWrongKey
              : _textOf(l10n, refusal),
        );
      case ObbyEventModelChanged():
        closeSheet();
      case _:
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return SheetColumn(
      action: l10n.channelsJoin,
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: _join,
      children: [PasswordField(_key, label: l10n.joinKey)],
    );
  }
}
