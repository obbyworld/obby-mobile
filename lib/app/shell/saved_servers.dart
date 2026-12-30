import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/server_rail.dart';
import 'package:obby_mobile/features/servers/server_rail_model.dart';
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
        builder: (context, _) => ServerRail(
          entries: [for (final server in servers) _entryOf(startup, server)],
          order: const OrderTree().including(servers),
          selectedId: shell.server,
          pictureBuilder: (context, server, fallback) => GatedPicture(
            server: server,
            address: _iconOf(startup.connections?[server]),
            fallback: fallback,
          ),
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
    );
  }

  static List<Listenable?> _sourcesOf(Startup startup, String server) {
    final session = startup.connections?[server];
    return [
      startup.values.of(Setting.serverName, server: server),
      startup.values.of(Setting.isEnabled, server: server),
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
      unread: news?.unread ?? 0,
      mentions: news?.mentions ?? 0,
    );
  }

  static String? _iconOf(Session? session) {
    final said = session?.state.value.isupport;
    return said?['draft/ICON'] ?? said?['ICON'];
  }
}
