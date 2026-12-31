import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/app/shell/join_channel.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

/// Has the channels #tea, #coffee, which is private to those who know that the
/// key is `beans`, #club for the invited, and #lounge, which leads to #tea.
bool _answer(ScriptedClient client, String line) {
  void say(String reply) => client.say(':irc.test $reply');
  switch (line.split(' ')) {
    case ['USER', ...]:
      client.answer(line);
      say('005 ${client.nick} ELIST=UM :are supported');
      return true;
    case ['LIST' || 'list', ...]:
      say('321 ${client.nick} Channel :Users Name');
      say('322 ${client.nick} #tea 7 :[+nt] Green or black');
      say('322 ${client.nick} #coffee 42 :Beans');
      say('322 ${client.nick} #club 3 :');
      say('322 ${client.nick} #lounge 2 :');
      say('323 ${client.nick} :End');
      return true;
    case ['JOIN', '#coffee', ...final key] when key.firstOrNull != 'beans':
      say('475 ${client.nick} #coffee :Cannot join channel (+k)');
      return true;
    case ['JOIN', '#lounge', ...]:
      say('470 ${client.nick} #lounge #tea :Forwarding to another channel');
      client.answer('JOIN #tea');
      return true;
    case ['JOIN', '#club', ...]:
      say('473 ${client.nick} #club :Cannot join channel (+i)');
      return true;
  }
  return false;
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  bool isShown(String text) => find.text(text).evaluate().isNotEmpty;
  Iterable<String> lists(ScriptedServer server) => server.clients
      .expand((client) => client.heard)
      .where((line) => line.toUpperCase().startsWith('LIST'));

  Future<void> findChannels(WidgetTester tester) async {
    await tester.tap(find.byType(NetworkHeader));
    await tester.tapText('Find channels');
  }

  testWidgets('a channel opened just as the server lets us in is joined', (
    tester,
  ) async {
    final server = await ScriptedServer.start(answer: _answer);
    await tester.open(await phoneOn(server.port, channels: const []));
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    await tester.until(() => startup.connections?['one'] != null);
    final session = startup.connections!['one']!;
    bool isIn() => session.state.value.phase == ConnectionPhase.registered;
    await tester.until(isIn);
    session.disconnect();
    await tester.until(() => !isIn());

    var wasIn = true;
    final joins = session.events
        .firstWhere((events) => events.any((it) => it is ObbyEventRegistered))
        .then((_) {
          wasIn = isIn();
          return joinChannels(session, ['#tea']);
        });
    session.connect();
    await tester.until(() => hasJoined(server, '#tea'));
    await joins;
    expect(wasIn, isFalse, reason: 'the state comes after the event');
    await tester.leave();
  });

  testWidgets('a reader finds a channel in the list and joins it', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final server = await ScriptedServer.start(answer: _answer);
    await tester.open(await phoneOn(server.port, channels: const []));
    await tester.until(() => server.clients.isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(lists(server), isEmpty, reason: 'nobody looks at the list yet');

    await findChannels(tester);
    await tester.untilShown('#tea');
    expect(find.text('Green or black'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('#coffee')).dy,
      lessThan(tester.getTopLeft(find.text('#tea')).dy),
    );

    await tester.enterText(find.byType(TextField), 'green');
    await tester.until(() => !isShown('#coffee'));
    await tester.tapText('#tea');
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.untilShown('The server has no older messages');

    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(milliseconds: 600));
    await findChannels(tester);
    await tester.untilShown('Joined');
    expect(lists(server), hasLength(1));
    await tester.leave();
  });

  testWidgets('a refused list is no problem of the server', (tester) async {
    final server = await ScriptedServer.start(
      answer: (client, line) => line.startsWith('WHO '),
    );
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    await findChannels(tester);
    await tester.until(
      () => find
          .textContaining('The server refused: Unknown command')
          .evaluate()
          .isNotEmpty,
    );
    server.clients.last.say(':irc.test NOTICE maya :Restart at noon');
    NoticesRow row() =>
        tester.widget(find.byType(NoticesRow, skipOffstage: false));
    await tester.until(() => row().isNew);
    expect(row().hasAlerts, isFalse);
    await tester.leave();
  });

  testWidgets('the filters are those that the server offers', (tester) async {
    final server = await ScriptedServer.start(answer: _answer);
    await tester.open(await phoneOn(server.port, channels: const []));
    await tester.until(() => server.clients.isNotEmpty);
    await findChannels(tester);
    await tester.untilShown('#tea');
    await tester.tap(find.byTooltip('Filters'));
    await tester.untilShown('Min users');
    expect(find.text('Created after (min ago)'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Min users'), '5');
    await tester.enterText(
      find.widgetWithText(TextField, 'Channel name mask'),
      '*ea*',
    );
    await tester.tapText('Apply and refresh');
    await tester.until(() => lists(server).length == 2);
    expect(lists(server).last, 'LIST >4,*ea*');
    await tester.leave();
  });

  testWidgets('a channel with a key asks for it until it is right', (
    tester,
  ) async {
    final server = await ScriptedServer.start(answer: _answer);
    final values = await tester.open(
      await phoneOn(server.port, channels: const []),
    );
    await tester.until(() => server.clients.isNotEmpty);
    await findChannels(tester);
    await tester.tapText('#coffee');
    await tester.untilShown('This channel needs a key');

    Future<void> enter(String key) async {
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Channel key'),
        key,
      );
      await tester.tapText('Join', of: FilledButton);
    }

    await tester.tapText('Enter the channel key');
    await enter('tea');
    await tester.untilShown('Wrong key, try again');
    await enter('beans');
    await tester.until(() => !isShown('Channel key'));
    await tester.until(() => !isShown('This channel needs a key'));
    expect(values.of(Setting.joinedChannels, server: 'one').value, ['#coffee']);
    final secrets = tester
        .state<ObbyAppState>(find.byType(ObbyApp))
        .startup!
        .secrets!;
    final saved = await secrets.read(
      secretOf(values, 'one', .channelKey, chat: '#coffee'),
    );
    expect(saved?.reveal(), 'beans');
    await tester.leave();
  });

  testWidgets('a closed channel says why', (tester) async {
    final server = await ScriptedServer.start(answer: _answer);
    await tester.open(await phoneOn(server.port, channels: const []));
    await tester.until(() => server.clients.isNotEmpty);
    await findChannels(tester);
    await tester.tapText('#club');
    await tester.untilShown('Only invited people can join this channel');
    server.clients.single.say(':${server.clients.single.nick}!u@h JOIN #club');
    await tester.until(
      () => !isShown('Only invited people can join this channel'),
    );
    await tester.leave();
  });

  testWidgets('a channel that sends us on names the other one', (tester) async {
    final server = await ScriptedServer.start(answer: _answer);
    await tester.open(await phoneOn(server.port, channels: const []));
    await tester.until(() => server.clients.isNotEmpty);
    await findChannels(tester);
    await tester.tapText('#lounge');
    await tester.untilShown('The server put you in #tea');
    await tester.tapText('Open channel');
    await tester.until(
      () => find.widgetWithText(ChatHeader, 'tea').evaluate().isNotEmpty,
    );
    expect(isShown('The server put you in #tea'), isFalse);
    await tester.leave();
  });

  testWidgets('a typed /list opens the channels', (tester) async {
    final server = await ScriptedServer.start(answer: _answer);
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.tapText('tea');
    await tester.enterText(find.byType(EditableText).last, '/list');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Send message'));
    await tester.until(() => lists(server).isNotEmpty);
    await tester.untilShown('#coffee');
    await tester.leave();
  });

  testWidgets('a typed /list says why it failed while the page still waits', (
    tester,
  ) async {
    final server = await ScriptedServer.start(
      answer: (_, line) => line.toUpperCase().startsWith('LIST'),
    );
    await tester.open(await phoneOn(server.port));
    await tester.until(() => hasJoined(server, '#tea'));
    await findChannels(tester);
    await tester.until(() => lists(server).isNotEmpty);
    await tester.binding.handlePopRoute();
    await tester.until(
      () => find.text('tea').hitTestable().evaluate().isNotEmpty,
    );
    await tester.tapText('tea');
    await tester.enterText(find.byType(EditableText).last, '/list');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Send message'));
    await tester.until(() => lists(server).length == 2);
    server.clients.last.say(':irc.test 263 maya LIST :Wait a while');
    await tester.until(
      () => find.textContaining('Wait a while').evaluate().isNotEmpty,
    );
    await tester.leave();
  });

  for (final refusal in [
    '263 maya LIST :Wait a while',
    '421 maya LIST :Wait a while',
    '481 maya :Wait a while',
    'FAIL LIST NOT_NOW :Wait a while',
  ]) {
    testWidgets('a typed /list says why it failed: $refusal', (tester) async {
      final server = await ScriptedServer.start(
        answer: (client, line) {
          if (!line.toUpperCase().startsWith('LIST')) return false;
          client.say(':irc.test $refusal');
          return true;
        },
      );
      await tester.open(await phoneOn(server.port));
      await tester.until(() => hasJoined(server, '#tea'));
      await tester.tapText('tea');
      await tester.enterText(find.byType(EditableText).last, '/list');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Send message'));
      await tester.until(
        () => find.textContaining('Wait a while').evaluate().isNotEmpty,
      );
      await tester.leave();
    });
  }
}
