import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/obby_client.dart' show ObbyClient;
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

import '../../engine/connected_session.dart';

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

ObbyEvent whoisEvent(Whois whois) => ObbyEventModelChanged(
  change: ModelChangeWhoisReceived(nick: whois.nick, whois: whois),
);

/// Somebody who tells a lot of themselves.
Future<Server> bookworm(WidgetTester tester) {
  final person = somePeople[1].person;
  return serverWith(
    tester,
    somePeople,
    person: Person.fromJson({
      ...person.toJson(),
      'metadata': {
        ...person.metadata,
        'pronouns': 'she/her',
        'homepage': 'https://books.example.org/marie/shelf',
        'status': 'Reading in the garden',
      },
    }),
    targets: [savedTarget('#tea')],
    onSend: (command) => [
      if (command is CommandWhois)
        whoisEvent(
          const Whois(
            nick: 'bookworm',
            username: '~books',
            host: 'E925565C8.12058D86.IP',
            realname: 'Reads all day',
            server: 'irc.example.org',
            serverInfo: 'Books and tea',
            account: 'bookworm',
            channels: ['@#library', '#tea', '~&#very-long-name-of-a-channel'],
            modes: '+iwx',
            securityGroups: ['known-users', 'webirc'],
            notes: ['is identified for this nick'],
            sessions: [
              WhoisSession(
                host: '~books@home.example.org',
                ip: '2001:db8:1234:5678:9abc:def0:1234:5678',
                encryption: LinkEncryptionEncrypted(
                  text: 'TLSv1.3-TLS_CHACHA20_POLY1305_SHA256',
                ),
                idleS: 340,
                signonMs: 1772440000000,
                country: 'Germany',
              ),
              WhoisSession(encryption: LinkEncryptionPlain(), idleS: 7300),
            ],
            complete: true,
          ),
        ),
    ],
  );
}

TargetSummary savedTarget(String name) => TargetSummary(
  name: name,
  isChannel: true,
  modes: const {},
  mayWrite: true,
  maySetTopic: .unknown,
  mayChangeModes: .no,
  mayInvite: .unknown,
  mayDeleteOthers: .no,
  namedModes: const {},
  channelMetadata: const {},
  memberCount: 0,
  unread: 0,
  mentions: 0,
  readMarker: const ReadMarkerNotTold(),
  typing: const [],
  encryption: const EncryptionStateNone(),
);

/// A bot with a command for all, one between us and the bot, and one that would
/// do something else.
Future<Server> weatherBot(WidgetTester tester) => serverWith(
  tester,
  somePeople,
  person: const Person(
    nick: 'Weather',
    bot: true,
    operator: false,
    metadata: {},
  ),
  bots: const [
    Bot(
      nick: 'weather',
      network: true,
      fromConfig: false,
      commands: [
        BotCommand(
          name: 'forecast',
          description: 'Tells how the weather of the next days will be',
          public: true,
          private: false,
          pm: false,
          options: [
            BotOption(name: 'city', kind: .text, required: true, choices: []),
            BotOption(
              name: 'days',
              kind: .integer,
              required: false,
              choices: [],
            ),
          ],
        ),
        BotCommand(
          name: 'warn',
          public: false,
          private: true,
          pm: false,
          options: [],
        ),
        BotCommand(
          name: 'raw QUIT',
          public: true,
          private: false,
          pm: false,
          options: [],
        ),
      ],
    ),
  ],
);

typedef Server = ({Session session, void Function(ModelChange change) change});

/// An engine where we are maya, with [people] in #tea.
ObbyClient engineWith(List<Member> people, Map<String, String> isupport) {
  final client = ObbyClient(const Config(nick: 'maya'));
  addTearDown(client.close);
  final tokens = [
    for (final MapEntry(:key, :value) in isupport.entries) '$key=$value',
  ];
  final lines = [
    ':irc.test 001 maya :Welcome',
    ':irc.test 005 maya ${tokens.join(' ')} :ok',
    ':maya!u@h JOIN #tea',
    for (final Member(:person, :prefixes) in people)
      ':irc.test 353 maya = #tea :$prefixes${person.nick}',
    ':irc.test 366 maya #tea :End',
  ];
  return client
    ..handleConnected(0, 0, secure: true)
    ..handleBytes(utf8.encode('${lines.join('\r\n')}\r\n'), 0, 0);
}

/// A server whose engine knows only [people], all in one channel. [onSend] says
/// what happens after a command.
Future<Server> serverWith(
  WidgetTester tester,
  List<Member> people, {
  Map<String, String> isupport = const {'PREFIX': '(qaohv)~&@%+'},
  List<String> caps = const ['draft/metadata-2'],
  String? account,
  List<NamedMode> offeredModes = const [],
  ExtendedBans extendedBans = const ExtendedBans(),
  Person? person,
  List<TargetSummary> targets = const [],
  List<Bot> bots = const [],
  List<ObbyEvent> Function(Command command)? onSend,
}) async {
  final changes = <ModelChange>[];
  late final engine = engineWith(people, isupport);
  final (_, session) = (await tester.runAsync(
    () => connectedSession(
      tester,
      isupport: isupport,
      caps: [for (final name in caps) Capability(name: name)],
      account: account,
      offeredModes: offeredModes,
      extendedBans: extendedBans,
      bots: bots,
      onRead: (call) => switch (call) {
        Read<List<Member>>() => people,
        Read<Person>() => person,
        Read<MemberDetails>() => call.read(engine),
        Read<List<TargetSummary>>() => targets,
        _ => null,
      },
      onSend: (command) {
        if (changes.isEmpty) return onSend?.call(command) ?? const [];
        return [ObbyEventModelChanged(change: changes.removeLast())];
      },
    ),
  ))!;
  return (
    session: session,
    change: (ModelChange change) {
      changes.add(change);
      session.send(const CommandSetAway());
    },
  );
}
