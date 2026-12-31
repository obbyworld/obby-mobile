import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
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
    actions: personActions(context, shell, session, nick),
  ),
);

List<RowAction> personActions(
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
  final isOwn = session.fold(nick) == session.fold(session.state.value.me.nick);
  return [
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
