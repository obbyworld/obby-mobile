import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';

String nameOfServer(ValueStore values, String server) {
  final name = values.of(Setting.serverName, server: server).value;
  return name.isEmpty ? values.of(Setting.host, server: server).value : name;
}

/// The link that brings others to [channel], or null when only our own way
/// leads there.
ServerLink? linkTo(ValueStore values, String server, String channel) {
  T of<T extends Object>(Setting<T> setting) =>
      values.of(setting, server: server).value;
  return of(Setting.bouncer).isEmpty && of(Setting.webSocketPath).isEmpty
      ? ServerLink.to(
          channel,
          host: of(Setting.host),
          port: of(Setting.port),
          isSecure: of(Setting.isSecure),
        )
      : null;
}

/// The session of a server, and those of its networks when it is a bouncer.
/// They come and go together.
List<Session> sessionsWith(Startup startup, String server) => [
  ?startup.connections?[server],
  for (final network in networksOf(startup.values, server))
    ?startup.connections?[network],
];

/// How the connection is doing. A server we are about to reach is on its way,
/// where the engine only knows that it is not connected.
ConnectionPhase phaseOf(Startup startup, String server) {
  final session = startup.connections?[server];
  final phase = session?.state.value.phase ?? ConnectionPhase.disconnected;
  final isOnItsWay =
      phase == ConnectionPhase.disconnected &&
      session?.problem.value == null &&
      startup.problem != StartProblem.failed &&
      startup.values.of(Setting.isEnabled, server: server).value;
  return isOnItsWay ? ConnectionPhase.negotiating : phase;
}

/// What the engine will say of the saved channels, before it has read them.
List<TargetSummary> savedChannels(ValueStore values, String server) => [
  for (final name in values.of(Setting.joinedChannels, server: server).value)
    savedTarget(values, server, name),
];

/// A chat we know nothing about but its name.
TargetSummary savedTarget(ValueStore values, String server, String name) =>
    TargetSummary(
      name: name,
      isChannel: values
          .of(Setting.channelPrefixes, server: server)
          .value
          .contains(name[0]),
      modes: const {},
      mayWrite: true,
      namedModes: const {},
      channelMetadata: const {},
      memberCount: 0,
      unread: 0,
      mentions: 0,
      readMarker: const ReadMarkerNotTold(),
      typing: const [],
      encryption: const EncryptionStateNone(),
    );

/// The same for the connection.
ClientState savedState(ValueStore values, String server) => ClientState(
  phase: ConnectionPhase.disconnected,
  can: const Abilities(
    reply: false,
    react: false,
    unreact: false,
    delete: false,
  ),
  me: LocalUser(
    nick: values.of(Setting.nick, server: server).value,
    modes: '',
    metadata: const {},
  ),
  caps: const [],
  isupport: const {},
  bouncerNetworks: const [],
  offeredModes: const [],
  commands: const [],
  bots: const [],
  services: const Services(openFileHosts: [], tokenServices: {}),
  watched: const [],
);
