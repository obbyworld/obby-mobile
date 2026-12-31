import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/features/profile/profile_page.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

/// Keeps what we say about ourselves, and refuses `they/them`.
bool answerProfile(ScriptedClient client, String line) {
  final nick = client.nick;
  final reply = switch (line.split(' ')) {
    ['METADATA', _, 'LIST'] => '761 $nick $nick status * :at sea',
    ['METADATA', '*', 'SET', 'pronouns', ...] =>
      'FAIL METADATA VALUE_INVALID :no pronouns here',
    ['METADATA', '*', 'SET', final key] => '766 $nick $nick $key :not set',
    ['METADATA', '*', 'SET', final key, ...final words] =>
      '761 $nick $nick $key * :${words.join(' ').replaceFirst(':', '')}',
    ['NICK', final wanted] when nick != '*' => () {
      if (wanted == 'taken') return '433 $nick taken :In use';
      client.nick = wanted;
      return null;
    }(),
    _ => null,
  };
  if (reply != null) client.say(':irc.test $reply');
  switch (line.split(' ')) {
    case ['NICK', final wanted] when nick != '*' && wanted != 'taken':
      client.say(':$nick!u@h NICK $wanted');
    case ['MODE', _, final modes]:
      client.say(':$nick MODE $nick :$modes');
    case ['SETNAME', ...]:
      client.say(':$nick!u@h $line');
    case ['CAP', 'END']:
      client
        ..answer(line)
        ..say(':irc.test 005 $nick BOT=B NICKLEN=9 :are supported');
    case _:
      return reply != null;
  }
  return true;
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<void> openProfile(WidgetTester tester) async {
    await tester.until(
      () =>
          find.text('Online').evaluate().isNotEmpty ||
          find.text('at sea').evaluate().isNotEmpty,
    );
    await tester.tapText('maya');
    await tester.tapText('Edit profile');
    await tester.until(() => find.byType(ProfilePage).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), text);
    await tester.pump();
  }

  List<String> changes(ScriptedServer server) => [
    for (final line in server.clients.last.heard)
      if (RegExp('^(METADATA [*] SET|NICK|SETNAME|MODE) ?').hasMatch(line))
        line,
  ];

  testWidgets('only what was edited goes to the server', (tester) async {
    final server = await ScriptedServer.start(
      offers: 'draft/metadata-2=max-value-bytes=20 setname',
      answer: answerProfile,
    );
    final values = await tester.open(await phoneOn(server.port));
    await tester.untilShown('at sea');
    await openProfile(tester);
    final before = changes(server).length;

    await type(tester, 'Status', '');
    await type(tester, 'Display Name', 'Maya Lind');
    await type(tester, 'Color', '#4cc38a');
    await type(tester, 'Real Name', 'Maya Lind');
    await type(tester, 'Nickname', 'ada');
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await tester.tapText('Save');
    await tester.until(() => find.byType(ProfilePage).evaluate().isEmpty);
    expect(changes(server).skip(before), [
      'METADATA * SET display-name :Maya Lind',
      'METADATA * SET color #4cc38a',
      'METADATA * SET status',
      'SETNAME :Maya Lind',
      'MODE maya +B',
      'NICK ada',
    ]);
    await tester.untilShown('Maya Lind');
    expect(values.of(Setting.nick, server: 'one').value, 'ada');
    expect(values.of(Setting.realName, server: 'one').value, 'Maya Lind');
    await tester.leave();
  });

  testWidgets('a space from the server is no edit', (tester) async {
    final server = await ScriptedServer.start(
      offers: 'draft/metadata-2',
      answer: (client, line) {
        if (line.startsWith('METADATA') && line.contains('LIST')) {
          client.say(
            ':irc.test 761 ${client.nick} ${client.nick} status * :at sea ',
          );
          return true;
        }
        return answerProfile(client, line);
      },
    );
    await tester.open(await phoneOn(server.port));
    await openProfile(tester);
    final save = find.widgetWithText(TextButton, 'Save');
    expect(tester.widget<TextButton>(save).enabled, isFalse);
    await tester.binding.handlePopRoute();
    await tester.until(() => find.byType(ProfilePage).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('says why nothing can be saved', (tester) async {
    final server = await ScriptedServer.start(
      offers: 'draft/metadata-2',
      answer: answerProfile,
    );
    await tester.open(await phoneOn(server.port));
    await openProfile(tester);
    await type(tester, 'Status', 'ashore');
    await server.stop();
    await tester.untilShown('Connect to the server to save your changes');
    expect(find.text('Extended profile unavailable'), findsNothing);
    expect(field('Status'), findsOne);
    await tester.leave();
  });

  testWidgets('a refusal shows at its field, and the rest is saved', (
    tester,
  ) async {
    final server = await ScriptedServer.start(
      offers: 'draft/metadata-2=max-value-bytes=20',
      answer: answerProfile,
    );
    final values = await tester.open(await phoneOn(server.port));
    await tester.untilShown('at sea');
    await openProfile(tester);
    final before = changes(server).length;

    await type(tester, 'Status', 'a status with too many letters');
    await type(tester, 'Homepage', 'example');
    await type(tester, 'Color', 'blue');
    await tester.tapText('Save');
    for (final problem in ['Use fewer', 'Enter a web', 'Enter a color']) {
      expect(find.textContaining(problem), findsOne);
    }
    expect(changes(server), hasLength(before));

    await type(tester, 'Status', 'reading');
    await type(tester, 'Homepage', '');
    await type(tester, 'Color', '');
    await type(tester, 'Pronouns', 'they/them');
    await type(tester, 'Nickname', 'taken');
    await type(tester, 'Real Name', 'Maya');
    await tester.tapText('Save');
    await tester.untilShown('The server refused: no pronouns here');
    expect(find.text('The server refused: In use'), findsOne);
    expect(changes(server).skip(before), [
      'METADATA * SET status reading',
      'METADATA * SET pronouns they/them',
      'NICK taken',
    ]);
    expect(values.of(Setting.nick, server: 'one').value, isNot('taken'));
    expect(values.of(Setting.realName, server: 'one').value, 'Maya');
    await tester.leave();
  });

  testWidgets('a server without profiles offers the names alone', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    await tester.open(await phoneOn(server.port));
    await openProfile(tester);
    expect(find.byType(TextField), findsExactly(2));
    expect(find.text('Extended profile unavailable'), findsOne);
    expect(server.clients.last.heard, isNot(contains(startsWith('METADATA'))));
    await tester.leave();
  });

  testWidgets('leaving with changes asks first', (tester) async {
    final server = await ScriptedServer.start(
      offers: 'draft/metadata-2',
      answer: answerProfile,
    );
    await tester.open(await phoneOn(server.port));
    await tester.untilShown('at sea');
    await openProfile(tester);
    final before = changes(server).length;
    Future<void> goBack() async {
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await type(tester, 'Status', 'reading');
    await goBack();
    await tester.untilShown('Discard your changes?');
    await tester.tapText('Cancel');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('reading'), findsOne);
    await goBack();
    await tester.tapText('Discard');
    await tester.until(() => find.byType(ProfilePage).evaluate().isEmpty);
    expect(changes(server), hasLength(before));

    await openProfile(tester);
    await goBack();
    await tester.until(() => find.byType(ProfilePage).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('the members show what they say of themselves', (tester) async {
    final server = await ScriptedServer.start(
      offers: 'draft/metadata-2',
      answer: (client, line) {
        final wanted = line.split(' ');
        if (wanted case ['METADATA', '*', 'SUB', ...]) {
          for (final (key, value) in [
            ('display-name', 'Bob Tea'),
            ('color', '#ff0000'),
            ('status', 'brewing'),
          ]) {
            if (wanted.contains(key)) {
              client.say(':bob!u@h METADATA bob $key * :$value');
            }
          }
        }
        return answerProfile(client, line);
      },
    );
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = '#tea',
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.until(
      () => find.byTooltip('Members').hitTestable().evaluate().isNotEmpty,
    );
    await tester.tap(find.byTooltip('Members'));
    await tester.untilShown('Bob Tea');
    await tester.untilShown('bob · brewing');
    final color = tester.widget<Text>(find.text('Bob Tea')).style!.color!;
    expect(HSLColor.fromColor(color).hue, closeTo(0, 1));

    await tester.tap(find.widgetWithText(MemberRow, 'maya').hitTestable());
    await tester.tapText('Edit profile');
    await tester.until(() => find.byType(ProfilePage).evaluate().isNotEmpty);
    expect(
      server.clients.last.heard.firstWhere((line) => line.contains(' SUB ')),
      contains('draft/emoji'),
      reason: 'a channel names its emoji pack there',
    );
    await tester.leave();
  });
}
