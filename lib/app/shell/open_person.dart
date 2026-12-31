import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/shell/own_profile.dart';
import 'package:obby_mobile/app/shell/server_link.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/members/ban_sheet.dart';
import 'package:obby_mobile/features/members/kick_sheet.dart';
import 'package:obby_mobile/features/members/person_profile.dart';
import 'package:obby_mobile/features/members/rank_sheet.dart';
import 'package:obby_mobile/features/members/rights.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/panes/side_bar.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:provider/provider.dart';

/// Lists what can be done with a person, wherever their name stands.
void showPersonMenu(
  BuildContext context,
  ShellState shell,
  Session session,
  String nick,
) {
  final channel = _channelOf(shell, session);
  final app = _appOf(context);
  unawaited(
    showObbySheet(
      app,
      title: shownName(nick),
      child: Builder(
        builder: (sheet) => _WithRights(
          session,
          channel,
          builder: (_) => Column(
            children: [
              for (final action in [
                RowAction(
                  label: L10n.of(app).chatViewProfile,
                  icon: Icons.person_outline_rounded,
                  onPressed: () => openPerson(app, shell, session, nick),
                ),
                ..._actionsFor(app, shell, session, channel, nick),
              ])
                ActionTile(
                  action,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    if (app.mounted) action.onPressed();
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// What opens a sheet can go away while it is open, and the sheet still has to
/// do what the reader asks for.
BuildContext _appOf(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).context;

/// The open channel, which is what the reader has in mind, or null.
String? _channelOf(ShellState shell, Session session) => switch (shell.chat) {
  final chat? when shell.server == session.server && session.isChannel(chat) =>
    chat,
  _ => null,
};

/// Builds again when the ranks in [channel] change. They are only read while
/// somebody listens.
class _WithRights extends StatelessWidget {
  const new(this.session, this.channel, {required this.builder});

  final Session session;
  final String? channel;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      session.state,
      if (channel case final channel?) session.membersOf(channel),
    ]),
    builder: (context, _) => builder(context),
  );
}

/// Shows who somebody is: beside the chat, or in a sheet over it where there is
/// no room.
void openPerson(
  BuildContext context,
  ShellState shell,
  Session session,
  String nick,
) {
  if (!isCompact(MediaQuery.of(context))) return shell.openPerson(nick);
  final app = _appOf(context);
  unawaited(
    showObbySheet(
      app,
      child: Builder(
        builder: (sheet) =>
            _profile(app, shell, session, nick, leave: Navigator.of(sheet).pop),
      ),
    ),
  );
}

/// The person that the reader asked for last.
class PersonPane extends StatelessWidget {
  const new(this.shell, {super.key});

  final ShellState shell;

  @override
  Widget build(BuildContext context) {
    final connections = context.watch<Startup>().connections;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SideBar(onClose: shell.closeSide, child: const SizedBox.shrink()),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                connections?.sessions,
                context.read<ValueStore>().of(Setting.ignoreList),
              ]),
              builder: (context, _) =>
                  switch ((connections?[shell.server ?? ''], shell.person)) {
                    (final session?, final nick?) => SingleChildScrollView(
                      child: _profile(context, shell, session, nick),
                    ),
                    _ => const SizedBox.expand(),
                  },
            ),
          ),
        ],
      ),
    );
  }
}

/// [leave] takes away what covers the chat that an action opens.
Widget _profile(
  BuildContext context,
  ShellState shell,
  Session session,
  String nick, {
  VoidCallback? leave,
}) {
  final channel = _channelOf(shell, session);
  return _WithRights(
    session,
    channel,
    builder: (_) => PersonProfile(
      key: ValueKey((session, shell.visit)),
      session: session,
      nick: nick,
      pictures: (_, metadata, fallback) => GatedPicture(
        server: session.server,
        address: metadata['avatar'],
        fallback: fallback,
      ),
      actionsFor: (nick) => [
        for (final action in _actionsFor(
          context,
          shell,
          session,
          channel,
          nick,
        ))
          RowAction(
            label: action.label,
            icon: action.icon,
            isDanger: action.isDanger,
            onPressed: () {
              leave?.call();
              if (context.mounted) action.onPressed();
            },
          ),
      ],
      onChannel: (channel) {
        leave?.call();
        openOrAskToJoin(context, shell, session, [channel]);
      },
      onLink: (address) =>
          unawaited(openChatLink(context, (_) {}, address, address)),
      runnerOf: (nick, command) {
        final chat = _chatFor(session, channel, nick, command);
        return chat == null
            ? null
            : () {
                leave?.call();
                shell.openChat(
                  server: session.server,
                  chat: chat,
                  line: '/${command.name}@$nick ',
                );
              };
      },
    ),
  );
}

/// Where a command of the bot [nick] runs: in the open [channel], or else
/// between us and the bot.
String? _chatFor(
  Session session,
  String? channel,
  String nick,
  BotCommand command,
) {
  if (channel != null &&
      (command.public || command.private) &&
      memberIn(session.membersOf(channel).value, nick, session.fold) != null) {
    return channel;
  }
  return command.pm ? nick : null;
}

/// Lists the bots of a server that we know of.
void showBots(BuildContext context, ShellState shell, Session session) =>
    unawaited(
      showRowSheet(
        context,
        title: L10n.of(context).botsTitle,
        actions: [
          for (final Bot(:nick) in session.state.value.bots)
            RowAction(
              label: shownName(nick),
              icon: Icons.smart_toy_outlined,
              onPressed: () => openPerson(context, shell, session, nick),
            ),
        ],
      ),
    );

List<RowAction> _actionsFor(
  BuildContext context,
  ShellState shell,
  Session session,
  String? channel,
  String nick,
) {
  final l10n = L10n.of(context);
  final ignored = context.read<ValueStore>().of(Setting.ignoreList);
  final everywhere = '$nick!*@*';
  bool isSame(String mask) => session.fold(mask) == session.fold(everywhere);
  final isIgnored = ignored.value.any(isSame);
  final ClientState(:me, :phase) = session.state.value;
  final isOwn = session.fold(nick) == session.fold(me.nick);
  return [
    if (isOwn && phase == .registered)
      RowAction(
        label: l10n.profileEdit,
        icon: Icons.badge_outlined,
        onPressed: () => editProfile(context, session.server),
      ),
    if (!isOwn)
      RowAction(
        label: l10n.channelsOpenPrivateChat,
        icon: Icons.chat_bubble_outline_rounded,
        onPressed: () => shell.openChat(server: session.server, chat: nick),
      ),
    RowAction(
      label: l10n.channelsCopyNickname,
      icon: Icons.copy_rounded,
      onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: nick))),
    ),
    if (!isOwn)
      RowAction(
        label: isIgnored ? l10n.membersUnignore : l10n.membersIgnore,
        icon: isIgnored
            ? Icons.visibility_outlined
            : Icons.visibility_off_outlined,
        onPressed: () => ignored.value = [
          for (final mask in ignored.value)
            if (!isSame(mask)) mask,
          if (!isIgnored) everywhere,
        ],
      ),
    if (channel != null) ..._moderationFor(context, session, channel, nick),
  ];
}

List<RowAction> _moderationFor(
  BuildContext context,
  Session session,
  String channel,
  String nick,
) {
  final ClientState(:phase, :me, :isupport) = session.state.value;
  if (phase != .registered) return const [];
  final l10n = L10n.of(context);
  final rights = Rights.of(
    session.membersOf(channel).value,
    me: me.nick,
    nick: nick,
    isupport: isupport,
    fold: session.fold,
  );
  return [
    if (rights.ranks.isNotEmpty)
      RowAction(
        label: l10n.moderationRanks,
        icon: Icons.shield_outlined,
        onPressed: () => showRankSheet(context, session, channel, nick),
      ),
    if (rights.canSilence)
      RowAction(
        label: l10n.moderationMute,
        icon: Icons.voice_over_off_outlined,
        isDanger: true,
        onPressed: () => unawaited(
          showBanSheet(context, session, channel, nick, isSilence: true),
        ),
      ),
    if (rights.canKick)
      RowAction(
        label: l10n.moderationKick,
        icon: Icons.logout_rounded,
        isDanger: true,
        onPressed: () => showKickSheet(context, session, channel, nick),
      ),
    if (rights.canBan)
      RowAction(
        label: l10n.moderationBan,
        icon: Icons.block_rounded,
        isDanger: true,
        onPressed: () => unawaited(
          showBanSheet(context, session, channel, nick, isSilence: false),
        ),
      ),
  ];
}
