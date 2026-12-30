import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/features/servers/public_servers.dart';
import 'package:obby_mobile/features/servers/server_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:provider/provider.dart';

/// Asks for a new server, or for who the reader is on [picked], and opens it.
void addServer(BuildContext context, ShellState shell, {PublicServer? picked}) {
  final startup = context.read<Startup>();
  unawaited(
    showObbySheet<void>(
      context,
      title: picked?.name ?? L10n.of(context).serversAdd,
      child: ServerForm(
        values: startup.values,
        secrets: () => startup.secrets,
        link: picked?.link,
        name: picked?.name ?? '',
        onSaved: (server, {required takesHistory}) {
          startup.connections?.add(server);
          shell.openServer(server);
        },
      ),
    ),
  );
}
