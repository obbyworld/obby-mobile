import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/chat/chat_view.dart';
import 'package:obby_mobile/features/members/member_list.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/features/members/person_profile.dart';
import 'package:obby_mobile/ui/avatar/person_name.dart';
import 'package:provider/provider.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../ui/panes/pane_harness.dart';
import 'live_app.dart';

void main() {
  // The navigator takes a held finger away by such an event.
  LiveTestWidgetsFlutterBinding.ensureInitialized()
          .shouldPropagateDevicePointerEvents =
      true;

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  final bob = find.widgetWithText(MemberRow, 'bob').hitTestable();
  final list = find.byType(MemberList).hitTestable();
  bool isShown(Finder finder) => finder.evaluate().isNotEmpty;

  /// What the server answers about them. It does not answer about others.
  final whois = <String, List<String>>{};
  void isAt(
    String nick,
    String host,
    String realname, {
    String? account,
    String channels = '#tea',
  }) => whois[nick] = [
    ':irc.test 311 maya $nick u $host * :$realname',
    ':irc.test 319 maya $nick :$channels',
    if (account != null) ':irc.test 330 maya $nick $account :is logged in as',
    ':irc.test 318 maya $nick :End',
  ];
  void isNobody(String nick) => whois[nick] = [
    ':irc.test 401 maya $nick :No such nick',
    ':irc.test 318 maya $nick :End',
  ];
  setUp(() {
    whois.clear();
    isAt('bob', 'h', 'Likes tea');
  });

  Future<ScriptedServer> open(
    WidgetTester tester,
    Size size, {
    bool speaksWebSocket = false,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final bans = <String>[];
    final server = await ScriptedServer.start(
      speaksWebSocket: speaksWebSocket,
      answer: (client, line) {
        if (line.startsWith('MODE #tea +b ')) {
          bans.add(line.split(' ').last);
          client.say(':maya!u@h $line');
          return true;
        }
        if (line.startsWith('MODE #tea b')) {
          for (final ban in bans) {
            client.say(':irc.test 367 maya #tea $ban');
          }
          client.say(':irc.test 368 maya #tea :End');
          return true;
        }
        if (!line.startsWith('WHOIS ') || line == 'WHOIS maya') return false;
        whois[line.substring('WHOIS '.length)]?.forEach(client.say);
        return true;
      },
    );
    await tester.open(
      await phoneOn(
        server.port,
        channels: ['#tea', '#coffee'],
        change: (values) => values
          ..of(Setting.openChat, server: 'one').value = '#tea'
          ..of(Setting.webSocketPath, server: 'one').value = speaksWebSocket
              ? '/'
              : '',
      ),
    );
    await tester.until(() => hasJoined(server, '#coffee'));
    return server;
  }

  Finder inProfile(String text) => find.descendant(
    of: find.byType(PersonProfile),
    matching: find.textContaining(text),
  );
  bool profileSays(String text) => isShown(inProfile(text));

  /// The profile of bob beside the chat.
  Future<ScriptedServer> openBob(WidgetTester tester) async {
    final server = await open(tester, const Size(1280, 1000));
    await tester.until(() => isShown(bob));
    await tester.tap(bob);
    await tester.until(() => isShown(find.byType(PersonProfile)));
    return server;
  }

  testWidgets('the header of a channel leads to its members', (tester) async {
    await open(tester, const Size(360, 800));
    await tester.until(() => isShown(find.byTooltip('Members').hitTestable()));
    expect(isShown(list), isFalse);
    await tester.tap(find.byTooltip('Members'));
    await tester.until(() => isShown(bob));

    final ignored = tester
        .element(find.byType(MemberList))
        .read<ValueStore>()
        .of(Setting.ignoreList);
    final before = ignored.value;
    await tester.longPress(bob);
    await tester.tapText('Ignore user');
    expect(ignored.value, [...before, 'bob!*@*']);
    await tester.until(() => !isShown(find.byType(BottomSheet)));
    await tester.longPress(bob);
    await tester.tapText('View profile');
    await tester.untilShown('Likes tea');
    await tester.tapText('Unignore user');
    expect(ignored.value, before);

    await tester.until(() => !isShown(find.byType(BottomSheet)));
    await tester.tap(bob);
    await tester.tapText('Open private chat');
    await tester.until(() => !isShown(list));
    expect(find.byTooltip('Members'), findsNothing);
    await tester.leave();
  });

  testWidgets('a wide window shows the members until the reader closes them', (
    tester,
  ) async {
    await open(tester, const Size(1280, 800));
    await tester.until(() => isShown(bob));
    expect(find.byTooltip('Members'), findsNothing);
    await tester.tap(find.widgetWithText(ChatRow, 'coffee'));
    await tester.until(() => isShown(bob));

    await tester.tap(find.byType(CloseButton));
    await tester.until(() => !isShown(list));
    await tester.tap(find.widgetWithText(ChatRow, 'tea'));
    await tester.pump(const Duration(seconds: 1));
    expect(isShown(list), isFalse);

    await tester.tap(find.byTooltip('Members'));
    await tester.until(() => isShown(bob));
    await tester.tap(bob);
    await tester.until(() => isShown(find.byType(PersonProfile)));
    await tester.tap(find.byType(CloseButton));
    await tester.until(() => isShown(bob));
    await tester.leave();
  });

  bool isVerified(WidgetTester tester) => tester
      .widget<PersonBadges>(
        find.descendant(
          of: find.byType(PersonProfile),
          matching: find.byType(PersonBadges),
        ),
      )
      .isVerified;

  testWidgets('nobody inherits the mark of somebody who left', (tester) async {
    isAt('bob', 'old.host', 'The real Bob', account: 'bob');
    final server = await openBob(tester);
    await tester.until(() => profileSays('The real Bob'));
    expect(isVerified(tester), isTrue);

    // The server is slow to tell who the new one is.
    whois.clear();
    server.clients.last
      ..say(':bob!u@old.host QUIT :bye')
      ..say(':bob!x@new.host JOIN #tea')
      ..say(':bob!x@new.host PRIVMSG #tea :trust me');
    await tester.untilShown('trust me');
    await tester.until(() => !isVerified(tester));
    expect(profileSays('The real Bob'), isFalse);
    expect(profileSays('old.host'), isFalse);
    await tester.leave();
  });

  testWidgets('a profile follows whoever has the nick now', (tester) async {
    isAt('bob', 'old.host', 'The real Bob', account: 'bob');
    final server = await openBob(tester);
    await tester.until(() => profileSays('The real Bob'));

    isNobody('bob');
    server.clients.last.say(':bob!u@old.host QUIT :bye');
    await tester.until(() => profileSays('Offline'));
    expect(profileSays('The real Bob'), isFalse);

    isAt('bob', 'new.host', 'Another Bob');
    server.clients.last.say(':bob!x@new.host JOIN #tea');
    await tester.until(() => profileSays('Another Bob'));
    expect(profileSays('Online'), isTrue);

    isAt('bob', 'new.host', 'After the break');
    await tester.runAsync(server.clients.last.hangUp);
    await tester.until(() => profileSays('After the break'));
    await tester.leave();
  });

  testWidgets('what we knew of somebody who is gone does not come back', (
    tester,
  ) async {
    isAt('eve', 'old.host', 'The real Eve', account: 'eve');
    final server = await open(tester, const Size(1280, 1000));
    await tester.until(() => isShown(bob));
    server.clients.last.say(':eve!u@old.host PRIVMSG maya :hello');
    final eve = find.widgetWithText(ChatRow, 'eve');
    await tester.until(() => isShown(eve));
    await tester.tap(eve);
    Future<void> openEve() async {
      final header = find.descendant(
        of: find.byType(ChatHeader),
        matching: find.text('eve'),
      );
      await tester.until(() => isShown(header.hitTestable()));
      await tester.tap(header);
    }

    await openEve();
    await tester.until(() => profileSays('The real Eve'));
    isNobody('eve');
    await openEve();
    await tester.until(() => profileSays('Offline'));
    expect(profileSays('The real Eve'), isFalse);
    expect(isVerified(tester), isFalse);
    await tester.leave();
  });

  testWidgets('a profile opens for the person whom the reader taps', (
    tester,
  ) async {
    whois.clear();
    isAt('robert', 'old.host', 'The first');
    final server = await openBob(tester);
    // Nobody answers for the nick that they had when we asked.
    server.clients.last.say(':bob!u@old.host NICK robert');
    await tester.until(() => profileSays('The first'));

    isAt('bob', 'new.host', 'The second');
    server.clients.last
      ..say(':bob!x@new.host JOIN #tea')
      ..say(':bob!x@new.host PRIVMSG #tea :hello');
    await tester.untilShown('hello');
    expect(profileSays('The first'), isTrue);
    await tester.tap(
      find.descendant(of: find.byType(ChatView), matching: find.text('bob')),
    );
    await tester.until(() => profileSays('The second'));
    await tester.leave();
  });

  testWidgets('a channel in a profile opens, or asks before we join', (
    tester,
  ) async {
    isAt('bob', 'h', 'Likes tea', channels: '#secret #coffee');
    final server = await openBob(tester);
    final header = find.byType(ChatHeader);
    await tester.tapText('#coffee', of: ActionChip);
    await tester.until(
      () => isShown(find.descendant(of: header, matching: find.text('coffee'))),
    );
    final members = find.widgetWithText(MemberRow, 'bob').hitTestable();
    await tester.until(() => isShown(members));
    await tester.tap(members);
    await tester.tapText('#secret', of: ActionChip);
    await tester.tapText('Join');
    await tester.until(() => hasJoined(server, '#secret'));
    await tester.leave();
  });

  testWidgets('somebody can be ignored and heard again beside the chat', (
    tester,
  ) async {
    await openBob(tester);
    await tester.tapText('Ignore user');
    await tester.tapText('Unignore user');
    await tester.untilShown('Ignore user');
    await tester.leave();
  });

  for (final (name, goBack) in [
    (
      'the arrow',
      (WidgetTester tester) =>
          tester.tap(find.byType(BackButton).hitTestable()),
    ),
    ('the system', (WidgetTester tester) => tester.binding.handlePopRoute()),
    (
      'a gesture of the system',
      (WidgetTester tester) async {
        await tester.systemBackTo(0.1, start: true);
        await tester.systemBackTo(0.4);
        await tester.pump();
        await tester.systemBack('commitBackGesture');
      },
    ),
  ]) {
    testWidgets('$name leads from a profile back to the members', (
      tester,
    ) async {
      await open(tester, const Size(1000, 800));
      final members = find.byTooltip('Members').hitTestable();
      await tester.until(() => isShown(members));
      await tester.tap(members);
      await tester.until(() => isShown(bob));
      await tester.tap(bob);
      final profile = find.byType(PersonProfile).hitTestable();
      await tester.until(() => isShown(profile));
      await tester.pump(const Duration(milliseconds: 500));
      await goBack(tester);
      await tester.until(() => isShown(bob));
      expect(isShown(profile), isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      await goBack(tester);
      await tester.until(() => !isShown(list));
      await tester.leave();
    });
  }

  testWidgets('offers to kick somebody as soon as we may', (tester) async {
    final server = await open(tester, const Size(1280, 800));
    await tester.until(() => isShown(bob));
    await tester.longPress(bob);
    await tester.untilShown('Ignore user');
    expect(find.text('Kick user'), findsNothing);
    server.clients.single.say(':irc.test MODE #tea +o maya');
    await tester.tapText('Kick user');
    await tester.untilShown('Kick bob from #tea');
    await tester.tap(find.widgetWithText(FilledButton, 'Kick user'));
    await tester.untilShown('The server refused: Unknown command');
    expect(server.clients.single.heard, contains('KICK #tea bob'));
    await tester.leave();
  });

  testWidgets('offers no invite where there is no way to bring somebody', (
    tester,
  ) async {
    final server = await open(
      tester,
      const Size(1280, 800),
      speaksWebSocket: true,
    );
    final invite = find.byTooltip('Invite user');
    await tester.until(() => isShown(invite));
    server.clients.single.say(':irc.test MODE #tea +i');
    await tester.until(() => !isShown(invite));
    server.clients.single.say(':irc.test MODE #tea +o maya');
    await tester.until(() => isShown(invite));
    await tester.leave();
  });

  testWidgets('offers nothing against others after we were kicked', (
    tester,
  ) async {
    final server = await openBob(tester);
    server.clients.single.say(':irc.test MODE #tea +o maya');
    await tester.untilShown('Kick user');
    server.clients.single.say(':eve!u@h KICK #tea maya :bye');
    await tester.until(() => !isShown(find.text('Kick user')));
    expect(find.text('Ban user'), findsNothing);
    expect(find.text('Change rank'), findsNothing);
    await tester.leave();
  });

  testWidgets('offers what the server may refuse to one of its operators', (
    tester,
  ) async {
    final server = await open(tester, const Size(1280, 800));
    await tester.until(() => isShown(bob));
    server.clients.single.say(':maya MODE maya :+o');
    await tester.longPress(bob);
    await tester.tapText('Kick user');
    await tester.untilShown('Kick bob from #tea');
    await tester.tap(find.widgetWithText(FilledButton, 'Kick user'));
    await tester.untilShown('The server refused: Unknown command');
    await tester.leave();
  });

  testWidgets('a turn of the phone keeps what the reader asks for', (
    tester,
  ) async {
    final server = await open(tester, const Size(1280, 800));
    server.clients.single.say(':irc.test MODE #tea +o maya');
    // Our row goes above theirs.
    await tester.untilShown('Op  1');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.longPress(bob);
    await tester.untilShown('Ban user');
    tester.view.physicalSize = const Size(360, 800);
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapText('Ban user');
    await tester.untilShown('Ban bob from #tea');
    await tester.tap(find.byType(Switch));
    tester.view.physicalSize = const Size(1280, 800);
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(FilledButton, 'Ban user'));
    await tester.untilShown('bob is banned from #tea');
    await tester.leave();
  });

  testWidgets('back also leaves a profile where everything has room', (
    tester,
  ) async {
    await openBob(tester);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.until(() => isShown(bob));
    expect(isShown(find.byType(PersonProfile)), isFalse);
    expect(await tester.binding.handlePopRoute(), isFalse);
    await tester.leave();
  });
}
