import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/add_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/features/servers/server_rail.dart';
import 'package:obby_mobile/features/servers/server_rail_model.dart';
import 'package:obby_mobile/ui/panes/while_visible.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:provider/provider.dart';

/// The rail with the reader's own servers.
class SavedServers extends StatelessWidget {
  const new(this.shell, {super.key});

  final ShellState shell;

  @override
  Widget build(BuildContext context) {
    final startup = context.watch<Startup>();
    final values = startup.values;
    final saved = values.of(Setting.servers);
    return ValueListenableBuilder(
      valueListenable: saved,
      builder: (context, servers, _) => ListenableBuilder(
        listenable: Listenable.merge([
          for (final server in servers) ..._sourcesOf(startup, server),
        ]),
        builder: (context, _) => WhileVisible(
          builder: (context) => ServerRail(
            entries: [for (final server in servers) _entryOf(startup, server)],
            order: const OrderTree().including(servers),
            selectedId: shell.server,
            pictureBuilder: (context, server, fallback) => GatedPicture(
              server: server,
              address: values.of(Setting.icon, server: server).value,
              fallback: fallback,
            ),
            onAdd: () => addServer(context, shell),
            onHome: () => shell.openServer(null),
            onSelect: (server) => shell.openServer(
              server,
              chat: switch (values.of(Setting.openChat, server: server).value) {
                '' => null,
                final chat => chat,
              },
            ),
            onReconnect: (server) => startup.connections?[server]?.connect(),
            onOrderChanged: (order) =>
                saved.value = [for (final node in order.nodes) node.id],
          ),
        ),
      ),
    );
  }

  static List<Listenable?> _sourcesOf(Startup startup, String server) {
    final session = startup.connections?[server];
    return [
      startup.values.of(Setting.serverName, server: server),
      startup.values.of(Setting.isEnabled, server: server),
      startup.values.of(Setting.icon, server: server),
      session?.state,
      session?.problem,
      startup.news[session]?.total,
    ];
  }

  static ServerEntry _entryOf(Startup startup, String server) {
    final values = startup.values;
    final news = startup.news[startup.connections?[server]]?.total.value;
    return ServerEntry(
      id: server,
      name: nameOfServer(values, server),
      phase: phaseOf(startup, server),
      isOff: !values.of(Setting.isEnabled, server: server).value,
      hasAlert: switch (startup.connections?[server]?.problem.value) {
        BadAddress() ||
        UntrustedCertificate() ||
        PasswordMissing() ||
        LoginStepNeeded() ||
        LoginFailed() => true,
        Unreachable() || null => false,
      },
      unread: news?.unread ?? 0,
      mentions: news?.mentions ?? 0,
    );
  }
}
