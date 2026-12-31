import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/members/channel_settings/channel_settings_page.dart';
import 'package:obby_mobile/features/members/channel_settings/mask_list_page.dart';

import 'channel_settings_fixture.dart';
import 'members_fixture.dart';
import 'moderation_fixture.dart';

void main() {
  Future<void> open(WidgetTester tester, TeaRoom room) async {
    await openSheet(
      tester,
      (context) => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ChannelSettingsPage(
            room.server.session,
            '#tea',
            pictureBuilder: (_, _, fallback) => fallback,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    room.server.sent.clear();
  }

  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  final page = find.byType(ChannelSettingsPage);

  testWidgets('sends only what changed, in one line, and closes', (
    tester,
  ) async {
    final room = await TeaRoom.start(
      tester,
      modes: {'n': null, 't': null, 'k': 'old'},
    );
    await open(tester, room);
    await tester.enterText(field('Topic'), 'Week\ntwo');
    await tester.enterText(field('Client limit'), '20');
    await tester.enterText(field('Channel key'), '');
    await press(tester, find.text('Invite-only'));
    await press(tester, find.text('Protected topic'));
    await press(tester, find.text('10 seconds'));
    await press(tester, find.byTooltip('Save'));
    expect(room.server.takeSent(), [
      sentAs(
        const CommandSetMode(
          target: '#tea',
          modes: '-k+l+f+i-t',
          args: ['old', '20', '[1t#d]:10'],
        ),
      ),
      sentAs(const CommandSetTopic(channel: '#tea', topic: 'Week two')),
    ]);
    expect(page, findsNothing);
  });

  testWidgets('a server with fewer modes for each line gets more lines', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester, isupport: {'MODES': '1'});
    await open(tester, room);
    await press(tester, find.text('Invite-only'));
    await press(tester, find.text('Moderated'));
    await press(tester, find.byTooltip('Save'));
    expect(
      [for (final it in room.server.sent.whereType<CommandSetMode>()) it.modes],
      ['+i', '+m'],
    );
  });

  testWidgets('shows a refusal at its field, and keeps the rest', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester);
    room.refuses['l'] = refused('696', [
      'maya',
      '#Tea',
      'l',
      'x',
      'Not a number',
    ]);
    await open(tester, room);
    await tester.enterText(field('Client limit'), 'x');
    await press(tester, find.text('Moderated'));
    await tester.enterText(field('Channel name'), '#coffee');
    await press(tester, find.byTooltip('Save'));
    expect(find.text('The server refused: Not a number'), findsOneWidget);
    expect(
      room.server.sent.whereType<CommandRenameChannel>(),
      isEmpty,
      reason: 'the page is of the old name',
    );

    room.server.sent.clear();
    await press(tester, find.byTooltip('Save'));
    expect(
      room.server.sent.whereType<CommandSetMode>(),
      hasLength(1),
      reason: 'the reader can try the same again',
    );

    room.refuses.clear();
    room.server.sent.clear();
    await tester.enterText(field('Client limit'), '5');
    await press(tester, find.byTooltip('Save'));
    expect(room.server.sent.whereType<CommandSetMode>().single.modes, '+l');
    expect(
      room.server.sent.whereType<CommandRenameChannel>().single.newName,
      '#coffee',
    );
    expect(page, findsNothing);
  });

  testWidgets('a refused mode that is set all the same has worked', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester);
    room.spells = (value) => value.replaceFirst('d]', 'd60]');
    final answer = room.server.answers;
    room.server.answers = (command) => [
      if (command is CommandSetMode)
        refused('482', ['maya', '#Tea', 'You are no channel operator']),
      ...answer(command),
    ];
    await open(tester, room);
    await press(tester, find.text('5 seconds'));
    await press(tester, find.byTooltip('Save'));
    expect(page, findsNothing);
  });

  testWidgets('a mode without a letter goes by its name', (tester) async {
    final room = await TeaRoom.start(tester);
    await open(tester, room);
    await press(tester, find.text('Advanced'));
    expect(find.textContaining('issecure'), findsNothing);
    expect(find.text('Permanent channel'), findsNothing);
    await press(tester, find.text('Mode example.org/quiet-hours'));
    await press(tester, find.byTooltip('Save'));
    final CommandSetNamedMode(:name, set: isSet) = room.server.sent
        .whereType<CommandSetNamedMode>()
        .single;
    expect((name, isSet), ('example.org/quiet-hours', true));
  });

  testWidgets('what others change shows, but not over what is typed', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester);
    await open(tester, room);
    await tester.enterText(field('Client limit'), '20');
    room.server.session
      ..send(const CommandSetTopic(channel: '#tea', topic: 'Theirs'))
      ..send(const CommandSetMode(target: '#tea', modes: '+l', args: ['7']));
    await settle(tester);
    expect(find.text('Theirs'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
  });

  testWidgets('without a rank there is only what everybody may do', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester, rank: '+', maySetTopic: .no);
    room.lists['b'] = [const ListedMask(mask: '*!*@bad.example')];
    await open(tester, room);
    expect(find.byType(TextField), findsNothing);
    await press(tester, find.text('Bans'));
    expect(find.text('*!*@bad.example'), findsOneWidget);
    expect(find.byTooltip('Unban'), findsNothing);
    expect(
      find.text('Ask a channel operator to change this list'),
      findsOneWidget,
    );
  });

  testWidgets('offers the topic when it is not sure, and says who refused', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester, rank: '', maySetTopic: .unknown);
    final answer = room.server.answers;
    room.server.answers = (command) => [
      if (command is CommandSetTopic)
        refused('482', ['maya', '#Tea', 'Not an operator'])
      else
        ...answer(command),
    ];
    await open(tester, room);
    await tester.enterText(field('Topic'), 'Mine');
    await press(tester, find.byTooltip('Save'));
    expect(find.text('The server refused: Not an operator'), findsOneWidget);
  });

  testWidgets('everybody may change a topic that is not protected', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester, rank: '');
    await open(tester, room);
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(field('Topic'), 'Mine');
    await press(tester, find.byTooltip('Save'));
    expect(room.server.sent.whereType<CommandSetTopic>().single.topic, 'Mine');
  });

  testWidgets('takes a silence off, and puts it back', (tester) async {
    final room = await TeaRoom.start(tester);
    room.lists['b'] = [
      const ListedMask(mask: '~quiet:ada!*@*', by: 'maya!u@h', setMs: 0),
      const ListedMask(mask: 'bob!*@*'),
    ];
    await open(tester, room);
    await press(tester, find.text('Bans'));
    expect(find.text('Muted: ada'), findsOneWidget);
    expect(find.text('Banned: bob'), findsOneWidget);
    expect(find.byTooltip('Unban'), findsOneWidget);
    await press(tester, find.byTooltip('Unmute'));
    expect(room.lists['b']!.single.mask, 'bob!*@*');
    expect(find.text('~quiet:ada!*@*'), findsNothing);
    await press(tester, find.text('Undo'));
    expect(room.lists['b'], hasLength(2));
  });

  testWidgets('puts a ban back after the reader left the page', (tester) async {
    final room = await TeaRoom.start(tester);
    room.lists['b'] = [const ListedMask(mask: 'bob!*@*')];
    await open(tester, room);
    await press(tester, find.text('Bans'));
    await press(tester, find.byTooltip('Unban'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    room.refuses['b'] = refused('478', ['maya', '#Tea', 'bob!*@*', 'Full']);
    await press(tester, find.text('Undo'));
    expect(find.text('The server refused: Full'), findsOneWidget);
  });

  testWidgets('says whom a typed ban hits after the list moved', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester);
    room.lists['b'] = [
      for (var i = 0; i < 40; i++) ListedMask(mask: 'troll$i!*@*'),
    ];
    await open(tester, room);
    await press(tester, find.text('Bans'));
    await tester.enterText(find.byType(TextField), 'cafe.example.org');
    await tester.pump(MaskReachView.wait);
    expect(find.text('Hits ada, bob'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.byType(MaskReachView, skipOffstage: false), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.pump(MaskReachView.wait);
    expect(find.text('Hits ada, bob'), findsOneWidget);
  });

  testWidgets('says whom a typed ban hits, and sends all of it', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester);
    await open(tester, room);
    await press(tester, find.text('Bans'));
    expect(find.text('No bans yet, add one above'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'cafe.example.org');
    await tester.pump();
    expect(find.text('Hits ada, bob'), findsNothing, reason: 'still typing');
    await tester.pump(MaskReachView.wait);
    expect(find.text('Hits ada, bob'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '~country:DE');
    await tester.pump(MaskReachView.wait);
    expect(find.text('May hit others here too'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zoe');
    await tester.pump(MaskReachView.wait);
    expect(find.text('Hits nobody here now'), findsOneWidget);
    await press(tester, find.widgetWithText(FilledButton, 'Add ban'));
    expect(room.lists['b']!.single.mask, 'zoe!*@*');
    expect(find.text('zoe!*@*'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('keeps a typed ban that the server drops without a word', (
    tester,
  ) async {
    final room = await TeaRoom.start(tester);
    final answer = room.server.answers;
    room.server.answers = (command) =>
        command is CommandSetMode ? const [] : answer(command);
    await open(tester, room);
    await press(tester, find.text('Bans'));
    await tester.enterText(find.byType(TextField), '~foo:bar');
    await press(tester, find.widgetWithText(FilledButton, 'Add ban'));
    expect(find.text('The server did not change its list'), findsOneWidget);
    expect(find.text('~foo:bar'), findsOneWidget);
  });

  testWidgets('a mode without a name shows its letter', (tester) async {
    final room = await TeaRoom.start(
      tester,
      offered: const [
        NamedMode(name: 'inviteonly', kind: .flag, letter: 'i'),
        NamedMode(name: 'C', kind: .flag, letter: 'C'),
      ],
    );
    await open(tester, room);
    expect(find.text('Slow mode'), findsNothing);
    await press(tester, find.text('Advanced'));
    expect(find.text('Mode +C'), findsOneWidget);
  });
}
