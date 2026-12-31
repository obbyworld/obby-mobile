import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

import '../../engine/engine_fixture.dart';

Person person(
  String nick, {
  String? account,
  String? away,
  String? realname,
  bool bot = false,
  bool operator = false,
  Map<String, String> metadata = const {},
}) => Person(
  nick: nick,
  account: account,
  away: away,
  username: 'u',
  host: '$nick.example.org',
  realname: realname,
  bot: bot,
  operator: operator,
  metadata: metadata,
);

Member member(Person person, [String prefixes = '']) =>
    Member(person: person, prefixes: prefixes);

/// People as they are on any large server, with some who try to look like
/// somebody else. They come in the order of their nicks, as from the engine.
final List<Member> somePeople = [
  member(
    person('ada', away: 'Lunch, back at 2', metadata: {'color': '#ff8800'}),
    '@',
  ),
  member(
    person(
      'bookworm',
      realname: 'Reads all day',
      metadata: {'display-name': 'Marie-Theres Freifrau von Hohenstein'},
    ),
  ),
  member(person('dj', operator: true), '~@'),
  member(person('evil', metadata: {'display-name': 'ada\u{202e}\u{200b}'})),
  member(
    person(
      'evil2',
      metadata: {
        'display-name': 'a' * 5000,
        'status': '\x0304,01${'\u{202e}' * 50}You won, visit example.org',
      },
    ),
  ),
  member(person('Greta', realname: 'Greta'), '+'),
  member(
    person('hassan', metadata: {'display-name': 'حسن', 'status': 'مشغول'}),
  ),
  member(person('maya'), '+'),
  member(person('teabot', bot: true, realname: 'Ask me for a recipe'), '%'),
  member(person('Yuki|a-very-long-nick-that-does-not-fit-on-a-phone')),
];

typedef Server = ({Session session, void Function(ModelChange change) change});

/// A session that is connected without a worker, and whose engine knows only
/// [people], all in one channel. [onSend] says what happens after a command.
Future<Server> serverWith(
  WidgetTester tester,
  List<Member> people, {
  Map<String, String> isupport = const {'PREFIX': '(qaohv)~&@%+'},
  void Function()? onRead,
  List<ObbyEvent> Function(Command command)? onSend,
}) async => (await tester.runAsync(() async {
  final phone = await Phone.start()
    ..addServer('one', port: 1, nick: 'maya');
  final state = ClientState(
    phase: ConnectionPhase.registered,
    can: const Abilities(
      reply: false,
      react: false,
      unreact: false,
      delete: false,
    ),
    me: const LocalUser(nick: 'maya', modes: '', metadata: {}),
    caps: const [Capability(name: 'draft/metadata-2')],
    isupport: isupport,
    bouncerNetworks: const [],
    offeredModes: const [],
    commands: const [],
    bots: const [],
    watched: const [],
    services: const Services(openFileHosts: [], tokenServices: {}),
  );
  late final Session session;
  late int engine;
  session = Session(
    'one',
    (call) {
      switch (call) {
        case SetUp():
          engine = call.engine;
        case Read<ClientState>(:final answer):
          answer.send(state);
        case Read<List<Member>>(:final answer):
          onRead?.call();
          answer.send(people);
        case Read(:final answer):
          answer.send(null);
        case Send(:final command):
          session.handle(Happened(engine, onSend?.call(command) ?? const []));
        case _:
      }
    },
    values: phone.values,
    secrets: phone.secrets,
    drafts: phone.openDrafts(),
    disk: phone.disk,
    memory: phone.memory,
  );
  session.setUp();
  while (session.state.value.phase != ConnectionPhase.registered) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await tester.pump();
  }
  return (
    session: session,
    change: (ModelChange change) => session.handle(
      Happened(engine, [ObbyEventModelChanged(change: change)]),
    ),
  );
}))!;
