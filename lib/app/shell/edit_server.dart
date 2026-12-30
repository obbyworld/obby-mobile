import 'dart:async';

import 'package:drift/isolate.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/remove_server.dart';
import 'package:obby_mobile/features/servers/server_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:provider/provider.dart';

/// Lets the reader change how we reach a server.
Future<void> editServer(BuildContext context, Session session) async {
  final startup = context.read<Startup>();
  final Startup(:values, :history) = startup;
  if (history == null) return;
  final hasServerPassword = await _hasServerPassword(startup, session.server);
  if (!context.mounted) return;
  await showObbySheet<void>(
    context,
    title: L10n.of(context).serverEdit,
    child: ServerForm(
      values: values,
      secrets: () => startup.secrets,
      saved: (
        id: session.server,
        hasServerPassword: hasServerPassword,
        history: history,
      ),
      onSaved: (server, {required takesHistory}) =>
          values.of(Setting.isEnabled, server: server).value
          ? session.connect(takesHistory: takesHistory)
          : session.setUp(takesHistory: takesHistory),
    ),
  );
}

Future<bool> _hasServerPassword(Startup startup, String server) async {
  try {
    final id = SecretId(server, .serverPassword);
    return await startup.secrets?.read(id) != null;
  } on SecretException {
    return true;
  }
}

/// Deletes a server once the reader agreed.
Future<void> removeServer(
  BuildContext context,
  ShellState shell,
  Session session,
) async {
  final startup = context.read<Startup>();
  final Startup(:values, :history, :connections) = startup;
  if (history == null || connections == null) return;
  final server = session.server;
  final hasSaved = await hasHistory(networkOf(values, server), history);
  if (!context.mounted) return;
  await showObbySheet<void>(
    context,
    title: L10n.of(context)
        .serverAskRemove(shownName(nameOfServer(values, server))),
    child: RemoveServer(
      hasHistory: hasSaved,
      onRemove: ({required keepsHistory}) async {
        try {
          await connections.forget(server, keepsHistory: keepsHistory);
        } on SecretException {
          connections.add(server);
          return false;
        } on DriftRemoteException {
          connections.add(server);
          return false;
        }
        if (shell.server == server) shell.openServer(null);
        return true;
      },
    ),
  );
}
