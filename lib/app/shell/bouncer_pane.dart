import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/bouncer_networks.dart';
import 'package:obby_mobile/app/shell/edit_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/features/servers/bouncer/group_colour.dart';
import 'package:obby_mobile/features/servers/bouncer/network_form.dart';
import 'package:obby_mobile/features/servers/bouncer/network_list.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:provider/provider.dart';

/// What a bouncer shows while none of its own chats is open.
class BouncerPane extends StatelessWidget {
  const new(this.shell, this.session, this.networks, {super.key});

  final ShellState shell;
  final Session session;
  final BouncerNetworks networks;

  @override
  Widget build(BuildContext context) => NetworkList(
    networks: networks.value.values,
    isConnected: session.state.value.phase == ConnectionPhase.registered,
    onOpen: (network) => shell.openServer(networks.open(network)),
    onEdit: (network) => openNetworkForm(context, shell, session, network),
    onAdd: () => openNetworkForm(context, shell, session),
  );
}

/// Adds a network to a [bouncer], or changes [network].
void openNetworkForm(
  BuildContext context,
  ShellState shell,
  Session bouncer, [
  BouncerNetwork? network,
]) {
  final l10n = L10n.of(context);
  final values = context.read<Startup>().values;
  unawaited(
    showObbySheet<void>(
      context,
      title: network == null ? l10n.bouncerAdd : l10n.bouncerEditNetwork,
      child: Builder(
        builder: (sheet) => NetworkForm(
          session: bouncer,
          isSecure: Endpoint.of(
            values,
            bouncer.server,
            now: DateTime.now(),
          ).isSecure,
          network: network,
          onDelete: network == null
              ? null
              : () {
                  Navigator.pop(sheet);
                  unawaited(_removeNetwork(context, shell, bouncer, network));
                },
        ),
      ),
    ),
  );
}

Future<void> _removeNetwork(
  BuildContext context,
  ShellState shell,
  Session bouncer,
  BouncerNetwork network,
) async {
  final Startup(:connections, :news) = context.read<Startup>();
  final server = news[bouncer]?.networks.serverOf(network.id);
  if (connections?[server ?? ''] case final session?) {
    return await removeServer(context, shell, session);
  }
  final l10n = L10n.of(context);
  final isSure = await confirmDestructive(
    context,
    title: l10n.serverAskRemove(shownName(nameOfNetwork(network))),
    message: l10n.bouncerRemoves,
    action: l10n.bouncerRemove,
  );
  if (isSure) deleteFromBouncer(bouncer, network.id);
}

void deleteFromBouncer(Session bouncer, String id) =>
    bouncer.send(CommandManageBouncer(request: BouncerRequestDelete(id: id)));

void openGroupColour(BuildContext context, ValueStore values, String bouncer) =>
    unawaited(
      showObbySheet<void>(
        context,
        title: L10n.of(context).bouncerColour,
        child: GroupColour(values.of(Setting.accentColour, server: bouncer)),
      ),
    );
