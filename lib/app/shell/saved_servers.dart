import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/add_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/servers.dart';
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
          builder: (context) {
            final entries = _entriesOf(startup, servers);
            return ServerRail(
              entries: entries,
              order: const OrderTree().including(entries.map((it) => it.id)),
              selectedId: shell.server,
              pictureBuilder: (context, server, fallback) => GatedPicture(
                server: server,
                address: values.of(Setting.icon, server: server).value,
                fallback: fallback,
              ),
              onAdd: () => addServer(context, shell),
              onHome: () => shell.openServer(null),
              onSelect: (server) => _open(startup, server),
              onReconnect: (server) {
                for (final session in sessionsWith(startup, server)) {
                  session.connect();
                }
              },
              onOrderChanged: (order) {
                final byId = {for (final entry in entries) entry.id: entry};
                saved.value = [
                  for (final node in order.nodes)
                    ...switch (byId[node.id]) {
                      ServerEntry(:final id) => [id],
                      BouncerEntry(:final control, :final networks) => [
                        control.id,
                        for (final network in networks) network.id,
                      ],
                      null => const [],
                    },
                ];
              },
            );
          },
        ),
      ),
    );
  }

  void _open(Startup startup, String server) {
    final chat = startup.values.of(Setting.openChat, server: server).value;
    shell.openServer(server, chat: chat.isEmpty ? null : chat);
    final networks = startup.news[startup.connections?[server]]?.networks;
    if (chat.isEmpty && (networks?.isBouncer ?? false)) shell.findChannels();
  }

  /// A bouncer and its networks are one entry.
  static List<RailEntry> _entriesOf(Startup startup, List<String> servers) {
    final values = startup.values;
    String bouncerOf(String server) =>
        values.of(Setting.bouncer, server: server).value;
    return [
      for (final server in servers)
        if (!servers.contains(bouncerOf(server)))
          switch (networksOf(values, server)) {
            [] => _entryOf(startup, server),
            final networks => BouncerEntry(
              control: _entryOf(startup, server),
              networks: [
                for (final network in networks) _entryOf(startup, network),
              ].sortedBy((network) => network.name.toLowerCase()),
              accent: switch (values
                  .of(Setting.accentColour, server: server)
                  .value) {
                0 => null,
                final colour => Color(colour),
              },
            ),
          },
    ];
  }

  static List<Listenable?> _sourcesOf(Startup startup, String server) {
    final session = startup.connections?[server];
    return [
      startup.values.of(Setting.serverName, server: server),
      startup.values.of(Setting.isEnabled, server: server),
      startup.values.of(Setting.icon, server: server),
      startup.values.of(Setting.accentColour, server: server),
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
        NetworkGone() ||
        LoginStepNeeded() ||
        LoginFailed() => true,
        Unreachable() || null => false,
      },
      unread: news?.unread ?? 0,
      mentions: news?.mentions ?? 0,
    );
  }
}
