import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

import 'engine_fixture.dart';

/// A session that is connected without a worker. [onSend] says what happens
/// after a command, and [onRead] what the engine knows.
Future<(Phone, Session)> connectedSession(
  WidgetTester tester, {
  Phone? on,
  String server = 'one',
  Map<String, String> isupport = const {},
  String? sasl,
  String? account,
  String modes = '',
  bool isSecure = false,
  bool hasLink = false,
  List<NamedMode> offeredModes = const [],
  List<Capability> caps = const [],
  List<Bot> bots = const [],
  bool confirmsCommands = true,
  Services services = const Services(openFileHosts: [], tokenServices: {}),
  ExtendedBans extendedBans = const ExtendedBans(),
  Object? Function(Read<Object> call)? onRead,
  List<ObbyEvent> Function(Command command)? onSend,
  VoiceRoom? Function()? onCall,
  void Function(int engine)? onSetUp,
  ClientState Function(ClientState state)? onState,
}) async {
  final phone = on ?? await Phone.start()
    ..addServer(server, port: 1, isSecure: isSecure, nick: 'maya');
  ClientState state() => ClientState(
    phase: ConnectionPhase.registered,
    can: const Abilities(
      reply: false,
      react: false,
      unreact: false,
      delete: false,
    ),
    me: LocalUser(
      nick: 'maya',
      account: account,
      modes: modes,
      metadata: const {},
    ),
    caps: [
      const Capability(
        name: 'draft/account-registration',
        value: 'email-required',
      ),
      if (sasl != null) Capability(name: 'sasl', value: sasl),
      ...caps,
    ],
    confirmsCommands: confirmsCommands,
    extendedBans: extendedBans,
    isupport: isupport,
    bouncerNetworks: const [],
    offeredModes: offeredModes,
    commands: const [],
    bots: bots,
    watched: const [],
    services: services,
    call: onCall?.call(),
  );
  late final Session session;
  late int engine;
  session = Session(
    server,
    (call) {
      switch (call) {
        case SetUp():
          engine = call.engine;
          if (hasLink) {
            session.handle(LinkChanged(engine, isSecure: isSecure));
          }
          onSetUp?.call(engine);
        case Read<ClientState>(:final answer):
          answer.send(onState?.call(state()) ?? state());
        case Read(:final answer):
          answer.send(onRead?.call(call));
        case Send(:final command):
          session.handle(Happened(engine, onSend?.call(command) ?? const []));
        case FinishSaving(:final done) ||
            Remove(:final done) ||
            Reopen(:final done):
          done.send(null);
        case Connect() || Ask() || CheckLinks() || ChangeRules():
      }
    },
    values: phone.values,
    secrets: phone.secrets,
    drafts: phone.openDrafts(),
    disk: phone.disk,
    memory: phone.memory,
    gate: phone.gate,
  );
  session.setUp();
  while (session.state.value.phase != ConnectionPhase.registered) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await tester.pump();
  }
  return (phone, session);
}
