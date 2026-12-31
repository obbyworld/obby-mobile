import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/servers/public_servers.dart';
import 'package:obby_mobile/features/servers/server_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:provider/provider.dart';

/// The route of a sheet that a link has opened.
const linkRoute = 'link';

/// Asks for a new server, or for who the reader is on [picked], and opens it.
/// A [link] fills in what it says.
void addServer(
  BuildContext context,
  ShellState shell, {
  PublicServer? picked,
  ServerLink? link,
}) {
  final startup = context.read<Startup>();
  unawaited(
    showObbySheet<void>(
      context,
      name: link == null ? null : linkRoute,
      title: picked?.name ?? L10n.of(context).serversAdd,
      child: ServerForm(
        values: startup.values,
        secrets: () => startup.secrets,
        picked: picked?.link,
        link: link,
        name: picked?.name ?? '',
        onSaved: (server, {required takesHistory}) {
          startup.connections?.add(server);
          final channels = startup.values
              .of(Setting.joinedChannels, server: server)
              .value;
          if (channels.isEmpty) return shell.openServer(server);
          shell.openChat(server: server, chat: channels.first);
        },
      ),
    ),
  );
}
