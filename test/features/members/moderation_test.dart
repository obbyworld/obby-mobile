import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/features/members/ban_sheet.dart';
import 'package:obby_mobile/features/members/channel_settings/mask_reach.dart';
import 'package:obby_mobile/features/members/invite_links.dart';
import 'package:obby_mobile/features/members/invite_sheet.dart';
import 'package:obby_mobile/features/members/kick_sheet.dart';
import 'package:obby_mobile/features/members/rank_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';

import 'members_fixture.dart';
import 'moderation_fixture.dart';
import 'people.dart';

void main() {
  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
  }

  Finder button(String text) => find.widgetWithText(FilledButton, text);

  testWidgets('kicks with a reason, and shows why it was refused', (
    tester,
  ) async {
    final server = await Moderated.start(tester);
    server.answers = (_) => [
      refused('972', ['maya', 'KICK', 'ada is a channel admin']),
    ];
    await openSheet(
      tester,
      (context) => showKickSheet(context, server.session, '#tea', 'ada'),
    );
    expect(find.text('Kick ada from #tea'), findsOneWidget);
    expect(server.sent, isEmpty);
    await tester.enterText(find.byType(TextFormField), ' enough ');
    await press(tester, button('Kick user'));
    expect(
      find.text('The server refused: ada is a channel admin'),
      findsOneWidget,
    );
    expect(server.takeSent(), [
      sentAs(const CommandKick(channel: '#tea', nick: 'ada', reason: 'enough')),
    ]);

    server.answers = (_) => const [];
    await press(tester, button('Kick user'));
    expect(find.text('Kick ada from #tea'), findsNothing);
  });

  testWidgets('bans whom it says, and takes it back', (tester) async {
    final server = await Moderated.start(tester);
    await openSheet(
      tester,
      (context) => showBanSheet(
        context,
        server.session,
        '#tea',
        'ada',
        isSilence: false,
      ),
    );
    expect(find.text('Ban ada from #tea'), findsOneWidget);
    expect(find.text('*!*@cafe.example.org'), findsOneWidget);
    expect(find.text('Also hits bob'), findsOneWidget);
    await press(tester, find.text('1 hour'));
    expect(find.text('~time:60:*!*@cafe.example.org'), findsOneWidget);
    // The account hits nobody else, so it was chosen.
    await press(tester, button('Ban user'));
    expect(server.takeSent(), [
      sentAs(
        const CommandSetMode(
          target: '#tea',
          modes: '+b',
          args: ['~time:60:~account:ada_l'],
        ),
      ),
      sentAs(const CommandKick(channel: '#tea', nick: 'ada')),
    ]);
    expect(find.text('ada is banned from #tea'), findsOneWidget);
    await press(tester, find.text('Undo'));
    expect(
      server.takeSent().single,
      sentAs(
        const CommandSetMode(
          target: '#tea',
          modes: '-b',
          args: ['~time:60:~account:ada_l'],
        ),
      ),
    );
    expect(server.bans, isEmpty);
  });

  testWidgets('says that a ban did not come about, or a kick after it', (
    tester,
  ) async {
    final server = await Moderated.start(tester);
    server.answers = (command) => [
      if (command is CommandSetMode)
        refused('478', ['maya', '#tea', '~account:ada_l', 'List is full']),
    ];
    await openSheet(
      tester,
      (context) => showBanSheet(
        context,
        server.session,
        '#tea',
        'ada',
        isSilence: false,
      ),
    );
    await press(tester, button('Ban user'));
    expect(find.text('The server refused: List is full'), findsOneWidget);
    expect(server.sent.whereType<CommandKick>(), isEmpty);

    server.answers = (command) => switch (command) {
      CommandKick() => [
        refused('482', ['maya', '#tea', 'Not an operator']),
      ],
      _ => const [],
    };
    await press(tester, button('Ban user'));
    expect(
      find.text(
        'ada is banned but still here. '
        'The server refused: Not an operator',
      ),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('says that the server left its list as it is', (tester) async {
    final server = await Moderated.start(tester);
    server.dropsBans = true;
    await openSheet(
      tester,
      (context) => showBanSheet(
        context,
        server.session,
        '#tea',
        'ada',
        isSilence: false,
      ),
    );
    await press(tester, button('Ban user'));
    expect(find.text('The server did not change its list'), findsOneWidget);
    expect(server.sent.whereType<CommandKick>(), isEmpty);
  });

  testWidgets('nobody waits for what the engine dropped', (tester) async {
    final server = await Moderated.start(tester);
    server.answers = (_) => const [ObbyEventEventsLost(count: 1)];
    final answer = server.session.listMasks('#tea', 'b');
    await settle(tester);
    expect((await answer).worked, isFalse);
  });

  testWidgets('asks for an address, and warns of those it does not know', (
    tester,
  ) async {
    Member nameless(String nick, [String prefixes = '']) => member(
      Person.fromJson({...person(nick).toJson(), 'host': null}),
      prefixes,
    );
    final server = await Moderated.start(
      tester,
      people: [nameless('ada'), nameless('bob'), nameless('maya', '@')],
    );
    server.answers = (command) => [
      if (command is CommandWhois)
        whoisEvent(
          const Whois(
            nick: 'ada',
            host: 'cafe.example.org',
            channels: [],
            securityGroups: [],
            notes: [],
            sessions: [],
            complete: true,
          ),
        ),
    ];
    await openSheet(
      tester,
      (context) => showBanSheet(
        context,
        server.session,
        '#tea',
        'ada',
        isSilence: false,
      ),
    );
    expect(find.text('*!*@cafe.example.org'), findsOneWidget);
    expect(find.text('May hit others here too'), findsOneWidget);
    expect(
      tester
          .widget<RadioGroup<Reach>>(find.byType(RadioGroup<Reach>))
          .groupValue,
      Reach.nick,
    );
  });

  testWidgets('two quick taps open one sheet, which follows who is here', (
    tester,
  ) async {
    final people = [...teaRoom];
    final server = await Moderated.start(tester, people: people);
    Future<void> open(BuildContext context) =>
        showBanSheet(context, server.session, '#tea', 'ada', isSilence: false);
    await openSheet(tester, (context) {
      unawaited(open(context));
      expect(ModalRoute.of(context)!.isCurrent, isFalse);
    });
    expect(find.text('Ban ada from #tea'), findsOneWidget);
    expect(find.text('Also hits bob'), findsOneWidget);
    people.removeWhere((it) => it.person.nick == 'bob');
    server.answers = (_) => [
      changed(const ModelChangeMemberLeft(channel: '#tea', nick: 'bob')),
    ];
    server.session.send(const CommandRequestModes(channel: '#tea'));
    await settle(tester);
    expect(find.text('Also hits bob'), findsNothing);
  });

  testWidgets('what the reader is about to ban does not change by itself', (
    tester,
  ) async {
    final cafe = person('ada').toJson()..['host'] = 'cafe.example.org';
    final people = [member(Person.fromJson(cafe)), member(person('maya'), '@')];
    final server = await Moderated.start(tester, people: people);
    await openSheet(
      tester,
      (context) => showBanSheet(
        context,
        server.session,
        '#tea',
        'ada',
        isSilence: false,
      ),
    );
    Reach? chosen() => tester
        .widget<RadioGroup<Reach>>(find.byType(RadioGroup<Reach>))
        .groupValue;
    expect(chosen(), Reach.address);
    people.add(member(Person.fromJson({...cafe, 'nick': 'zoe'})));
    server.answers = (_) => [
      changed(ModelChangeMemberChanged(channel: '#tea', member: people.last)),
    ];
    server.session.send(const CommandRequestModes(channel: '#tea'));
    await settle(tester);
    expect(find.text('Also hits zoe'), findsOneWidget);
    expect(chosen(), Reach.address);
  });

  testWidgets('mutes without a kick, also when what opened it is gone', (
    tester,
  ) async {
    final hasOpener = ValueNotifier(true);
    addTearDown(hasOpener.dispose);
    final server = await Moderated.start(tester);
    await openSheet(
      tester,
      (context) =>
          showBanSheet(context, server.session, '#tea', 'ada', isSilence: true),
      hasOpener: hasOpener,
    );
    expect(find.text('Kick now as well'), findsNothing);
    hasOpener.value = false;
    await press(tester, button('Mute user'));
    expect(find.text('ada can no longer write in #tea'), findsOneWidget);
    expect(server.sent.whereType<CommandKick>(), isEmpty);
  });

  testWidgets('gives and takes the ranks we may', (tester) async {
    final server = await Moderated.start(tester);
    await openSheet(
      tester,
      (context) => showRankSheet(context, server.session, '#tea', 'bob'),
    );
    bool isOn(String rank) => tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, rank))
        .value;
    expect(find.byType(SwitchListTile), findsNWidgets(3));
    expect((isOn('Op'), isOn('Halfop'), isOn('Voice')), (false, false, true));

    server.answers = (_) => [
      refused('482', ['maya', '#tea', 'Not an operator']),
    ];
    await press(tester, find.text('Voice'));
    expect(find.text('The server refused: Not an operator'), findsOneWidget);
    server.answers = (_) => const [];
    await press(tester, find.text('Op'));
    expect(find.byType(FailureText), findsNothing);
    expect(
      [for (final it in server.sent.cast<CommandSetMode>()) it.modes],
      ['-v', '+o'],
    );
  });

  testWidgets('invites, and offers those who are not here', (tester) async {
    final server = await Moderated.start(
      tester,
      targets: [
        for (final nick in ['Adam', 'ada', 'carl'])
          TargetSummary.fromJson({
            ...savedTarget(nick).toJson(),
            'is_channel': false,
          }),
      ],
    );
    server.session.targets.addListener(() {});
    await settle(tester);
    await openSheet(
      tester,
      (context) =>
          showInviteSheet(context, server.session, '#tea', address: null),
    );
    expect(find.text('Invite links'), findsNothing);
    await tester.enterText(find.byType(TextFormField), 'ad');
    await settle(tester);
    expect(find.byType(ActionChip), findsOneWidget);
    await press(tester, find.widgetWithText(ActionChip, 'Adam'));
    server.answers = (_) => [
      refused('443', ['maya', 'Adam', '#tea', 'is already on channel']),
    ];
    await press(tester, button('Send invite'));
    expect(
      find.text('The server refused: is already on channel'),
      findsOneWidget,
    );
    server.answers = (_) => const [];
    await press(tester, button('Send invite'));
    expect(find.text('Adam is invited to #tea'), findsOneWidget);
  });

  testWidgets('who may not invite still finds the address', (tester) async {
    final server = await Moderated.start(
      tester,
      targets: [
        TargetSummary.fromJson({
          ...savedTarget('#tea').toJson(),
          'may_invite': 'no',
        }),
      ],
    );
    server.session.targets.addListener(() {});
    await settle(tester);
    await openSheet(
      tester,
      (context) => showInviteSheet(
        context,
        server.session,
        '#tea',
        address: .to('#tea', host: 'irc.example', port: 6697, isSecure: true),
      ),
    );
    expect(button('Send invite'), findsNothing);
    expect(find.text('ircs://irc.example:6697/%23tea'), findsOneWidget);
  });

  testWidgets('a code that nothing opens is not copied', (tester) async {
    final server = await Moderated.start(
      tester,
      caps: const ['obby.world/invitation'],
      account: 'maya',
    );
    server.answers = (_) => const [
      ObbyEventInviteLinks(
        links: [
          Invitation(shareId: 'a1', channel: '#tea', url: 'a1', redeemed: 0),
        ],
      ),
    ];
    await openPane(
      tester,
      Material(child: InviteLinks(server.session, '#tea', address: null)),
    );
    expect(find.text('a1'), findsOneWidget);
    expect(find.byTooltip('Copy'), findsNothing);
    expect(find.text('Create invite link'), findsNothing);
    expect(find.textContaining('gives only a code'), findsOneWidget);
    expect(find.byTooltip('Delete invite link'), findsOneWidget);
  });

  testWidgets('makes and deletes invite links', (tester) async {
    final server = await Moderated.start(
      tester,
      caps: const ['obby.world/invitation'],
      account: 'maya',
    );
    Invitation link(String id, String channel) => Invitation(
      shareId: id,
      channel: channel,
      url: 'https://irc.example.org/i/$id',
      redeemed: 0,
    );
    var links = [link('other', '#coffee')];
    server.answers = (command) {
      if (command is CommandCreateInviteLink) {
        links = [...links, link('new', '#Tea')];
      }
      if (command is CommandDeleteInviteLink) {
        links = [
          for (final it in links)
            if (it.shareId != command.shareId) it,
        ];
      }
      return [ObbyEventInviteLinks(links: links)];
    };
    await openPane(
      tester,
      Material(
        child: InviteLinks(
          server.session,
          '#tea',
          address: .to('#tea', host: 'irc.example', port: 6697, isSecure: true),
        ),
      ),
    );
    expect(find.text('ircs://irc.example:6697/%23tea'), findsOneWidget);
    expect(find.textContaining('https://'), findsNothing);
    await press(tester, find.text('Create invite link'));
    expect(find.text('https://irc.example.org/i/new'), findsOneWidget);
    expect(find.byTooltip('Copy'), findsNWidgets(2));
    await press(tester, find.byTooltip('Delete invite link'));
    expect(links, hasLength(2));
    await press(tester, button('Delete invite link'));
    expect(find.textContaining('https://'), findsNothing);
    expect([for (final it in links) it.shareId], ['other']);
  });
}
