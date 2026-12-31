import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/members/whois_facts.dart';

import 'members_fixture.dart';
import 'people.dart';

void main() {
  testWidgets('asks the server, and shows what it says', (tester) async {
    tester.view.physicalSize = const Size(720, 6000);
    final (channels, links) = (<String>[], <String>[]);
    final server = await bookworm(tester);
    await openProfile(
      tester,
      server,
      look: const Look(size: Size(360, 3000)),
      onChannel: channels.add,
      onLink: links.add,
    );
    for (final text in [
      'Marie-Theres Freifrau von Hohenstein',
      'bookworm',
      'Online',
      'Reads all day',
      'irc.example.org · Books and tea',
      'known-users, webirc',
      'is identified for this nick',
      'Session 1',
      'TLSv1.3-TLS_CHACHA20_POLY1305_SHA256',
      '5m',
      'Session 2',
      'Not encrypted',
      '2h',
    ]) {
      expect(find.text(text), findsAtLeast(1), reason: text);
    }
    await tester.tap(find.text('#library'));
    expect(channels, ['#library']);
    await tester.tap(find.text('books.example.org/marie/shelf'));
    expect(links, ['https://books.example.org/marie/shelf']);
  });

  testWidgets('tells how many connections there are that we may not see', (
    tester,
  ) async {
    for (final (count, isShown) in [(null, false), (1, false), (3, true)]) {
      final server = await serverWith(
        tester,
        somePeople,
        person: somePeople[1].person,
        onSend: (command) => [
          if (command is CommandWhois)
            whoisEvent(
              Whois(
                nick: 'bookworm',
                channels: const [],
                securityGroups: const [],
                notes: const [],
                sessions: const [
                  WhoisSession(encryption: LinkEncryptionUnknown(), idleS: 60),
                ],
                sessionCount: count,
                complete: true,
              ),
            ),
        ],
      );
      await openProfile(tester, server);
      expect(
        find.text('Sessions'),
        isShown ? findsOneWidget : findsNothing,
        reason: '$count',
      );
      expect(find.text('Secure connection'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('somebody who is not there is offline', (tester) async {
    final server = await serverWith(
      tester,
      const [],
      onSend: (command) => [
        if (command is CommandWhois)
          const ObbyEventModelChanged(
            change: ModelChangeWhoisReceived(nick: 'bookworm'),
          ),
      ],
    );
    await openProfile(tester, server);
    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets('stays with somebody who changes their nick', (tester) async {
    final server = await bookworm(tester);
    await openProfile(tester, server);
    server.change(const ModelChangeNickChanged(from: 'BookWorm', to: 'reader'));
    await settle(tester);
    expect(find.text('Write to reader'), findsOneWidget);
    expect(find.text('Reads all day'), findsOneWidget);
  });

  testWidgets('says what a bot can do, and where', (tester) async {
    final ran = <String>[];
    await openProfile(
      tester,
      await weatherBot(tester),
      nick: 'Weather',
      runnerOf: (nick, command) =>
          command.public ? () => ran.add('$nick ${command.name}') : null,
    );
    await tester.tap(find.text('/forecast <city> [days]'));
    await tester.tap(find.text('/warn'));
    expect(ran, ['weather forecast']);
    expect(find.text('Open a channel with this bot to run it'), findsOneWidget);
    expect(find.textContaining('QUIT'), findsNothing);
  });

  testWidgets('only an address of the web is a link', (tester) async {
    for (final homepage in [
      'javascript:alert(1)',
      'file:///etc',
      'irc://x/y',
    ]) {
      final server = await serverWith(
        tester,
        somePeople,
        person: person('ada', metadata: {'homepage': homepage}),
      );
      await openProfile(tester, server, nick: 'ada');
      expect(find.byIcon(Icons.link_rounded), findsNothing, reason: homepage);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('says how many channels it leaves out', (tester) async {
    final server = await serverWith(
      tester,
      somePeople,
      person: somePeople.first.person,
      onSend: (command) => [
        if (command is CommandWhois)
          whoisEvent(
            Whois(
              nick: 'ada',
              username: 'u',
              channels: [for (var i = 0; i < 112; i++) '#$i'],
              securityGroups: const [],
              notes: const [],
              sessions: const [],
              complete: true,
            ),
          ),
      ],
    );
    await openProfile(tester, server, nick: 'ada');
    expect(find.byType(ActionChip), findsNWidgets(100));
    expect(find.text('And 12 more channels'), findsOneWidget);
  });

  test('finds the channel behind the ranks', () {
    String found(String entry) => channelIn(
      entry,
      marks: '(qaohv)~&@%+',
      isChannel: (name) => '#&'.contains(name[0]),
    );
    expect(found('#tea'), '#tea');
    expect(found('@#tea'), '#tea');
    expect(found('~&@#tea'), '#tea');
    expect(found('&#tea'), '#tea');
    expect(found('@&local'), '&local');
    expect(found('&local'), '&local');
    expect(found('?@##tea'), '##tea');
  });
}
