import 'dart:async';

import 'package:drift/isolate.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/bouncer_pane.dart';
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

/// Lets the reader change how we reach a server. We reach a network through its
/// bouncer.
Future<void> editServer(BuildContext context, Session session) async {
  final startup = context.read<Startup>();
  final Startup(:values, :history) = startup;
  if (history == null) return;
  final server = values.linkOwner(session.server);
  final hasServerPassword = await _hasServerPassword(startup, server);
  if (!context.mounted) return;
  await showObbySheet<void>(
    context,
    title: L10n.of(context).serverEdit,
    child: ServerForm(
      values: values,
      secrets: () => startup.secrets,
      saved: (
        id: server,
        hasServerPassword: hasServerPassword,
        history: history,
      ),
      onSaved: (_, {required takesHistory}) {
        for (final session in sessionsWith(startup, server)) {
          session.useSettings(takesHistory: takesHistory);
        }
      },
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
  final networks = networksOf(values, server);
  final id = values.of(Setting.bouncerNetwork, server: server).value;
  final control = connections[values.linkOwner(server)];
  var hasSaved = false;
  for (final server in [server, ...networks]) {
    hasSaved = hasSaved || await hasHistory(networkOf(values, server), history);
  }
  if (!context.mounted) return;
  final l10n = L10n.of(context);
  String nameOf(String server) => shownName(nameOfServer(values, server));
  await showObbySheet<void>(
    context,
    title: l10n.serverAskRemove(nameOf(server)),
    child: RemoveServer(
      // A network that is added again gets another id, so nothing would find
      // its chats.
      hasHistory: hasSaved && id.isEmpty,
      note: id.isNotEmpty
          ? l10n.bouncerRemoves
          : networks.isNotEmpty
          ? l10n.bouncerRemovesToo(networks.map(nameOf).join(', '))
          : null,
      action: id.isEmpty ? l10n.serverRemove : l10n.bouncerRemove,
      onRemove: ({required keepsHistory}) async {
        // The bouncer goes last, since its networks need its address.
        for (final server in [...networks, server]) {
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
        }
        if (id.isNotEmpty) deleteFromBouncer(control!, id);
        return true;
      },
    ),
  );
}
