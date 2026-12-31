import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/shell/join_channel.dart';
import 'package:obby_mobile/app/shell/own_profile.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/members/person_profile.dart';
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
) => unawaited(
  showRowSheet(
    context,
    title: shownName(nick),
    actions: [
      RowAction(
        label: L10n.of(context).chatViewProfile,
        icon: Icons.person_outline_rounded,
        onPressed: () => openPerson(context, shell, session, nick),
      ),
      ..._actionsFor(context, shell, session, nick),
    ],
  ),
);

/// Shows who somebody is: beside the chat, or in a sheet over it where there is
/// no room.
void openPerson(
  BuildContext context,
  ShellState shell,
  Session session,
  String nick,
) {
  if (!isCompact(MediaQuery.of(context))) return shell.openPerson(nick);
  unawaited(
    showObbySheet(
      context,
      child: Builder(
        builder: (sheet) => _profile(
          context,
          shell,
          session,
          nick,
          leave: Navigator.of(sheet).pop,
        ),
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
          SideBar(
            onClose: shell.closeSide,
            onBack: shell.closeSide,
            child: const SizedBox.shrink(),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([connections?.sessions]),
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
}) => PersonProfile(
  key: ValueKey((session, session.fold(nick))),
  session: session,
  nick: nick,
  pictures: (_, metadata, fallback) => GatedPicture(
    server: session.server,
    address: metadata['avatar'],
    fallback: fallback,
  ),
  actionsFor: (nick) => [
    for (final action in _actionsFor(context, shell, session, nick))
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
    openChannel(shell, session, channel);
  },
  onLink: (address) =>
      unawaited(openChatLink(context, (_) {}, address, address)),
);

List<RowAction> _actionsFor(
  BuildContext context,
  ShellState shell,
  Session session,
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
  ];
}
