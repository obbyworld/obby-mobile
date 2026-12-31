import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';
import 'notification_shade.dart';
import 'saved_app.dart';

const _tea = '["one","#tea"]';
const _bob = '["one","bob"]';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Future<ScriptedServer> serverWith(
    HistoryServer tea, {
    Set<ScriptedClient> lost = const {},
  }) => ScriptedServer.start(
    offers: '${HistoryServer.offers} draft/read-marker draft/message-redaction',
    answer: (client, line) {
      if (lost.contains(client)) return true;
      if (line.split(' ') case [final label, 'WHOIS', final nick]) {
        client.say('$label :irc.test 318 $nick $nick :End');
        return true;
      }
      if (line.contains('JOIN')) {
        client
          ..say(':irc.test 900 maya maya!u@h maya :You are now logged in')
          ..say(':maya!u@h JOIN #tea')
          ..say(':irc.test MARKREAD #tea timestamp=2026-03-01T00:00:00.000Z');
        return true;
      }
      return line.contains('MARKREAD') || tea.answer(client, line);
    },
  );

  void turnOn(ValueStore values) {
    values.of(Setting.showNotifications).value = true;
    values.of(Setting.serverName, server: 'one').value = 'Tea House';
  }

  Finder said(String text) =>
      find.textContaining(text, findRichText: true).hitTestable();

  var number = 0;
  late DateTime start;
  setUp(() {
    number = 0;
    start = DateTime.utc(2026, 4);
  });
  void say(
    ScriptedServer server,
    String text, {
    String to = 'maya',
    String by = 'bob',
  }) {
    final time = start.add(Duration(seconds: ++number));
    server.clients.last.say(
      '@time=${time.toIso8601String()};msgid=n$number '
      ':$by!u@h PRIVMSG $to :$text',
    );
  }

  Future<ValueStore> openOn(
    WidgetTester tester,
    ScriptedServer server, {
    void Function(ValueStore values)? change,
    Stream<NotifiedChat> pressedChats = const Stream.empty(),
    bool hasWindow = true,
  }) async {
    final values = await tester.open(
      await phoneOn(
        server.port,
        change: (values) {
          turnOn(values);
          change?.call(values);
        },
      ),
      pressedChats: pressedChats,
      hasWindow: hasWindow,
    );
    await tester.until(() => hasJoined(server, '#tea'));
    return values;
  }

  testWidgets('a private message shows until another device reads it', (
    tester,
  ) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    await openOn(tester, server);
    say(server, 'are **you**\u202e here?');
    await tester.until(() => shade.shown.isNotEmpty);
    final (
      :channel,
      :network,
      :hidden,
      :says,
      note: _,
      about: _,
      canAnswer: _,
    ) = shade.shown[_bob]!;
    expect(says, ['bob: are you here?']);
    expect(channel, isNull);
    expect(network, 'Tea House');
    expect(hidden, 'New message');
    say(server, 'x' * 1200);
    await tester.until(() => shade.shown[_bob]!.says.length == 2);
    expect(shade.shown[_bob]!.says.last, 'bob: ${'x' * 1000}');
    expect(shade.sounds, 1);
    server.clients.last.say(
      ':irc.test MARKREAD bob timestamp=2026-05-01T00:00:00.000Z',
    );
    await tester.until(() => shade.shown.isEmpty);
    expect(shade.sounds, 1);
    await tester.leave();
  });

  testWidgets('a channel tells only of what is about us', (tester) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    final values = await openOn(tester, server);
    say(server, 'maya: tea?', to: '#Tea');
    say(server, 'so much to say', to: '#Tea');
    await tester.until(() => shade.shown.isNotEmpty);
    say(server, 'hello');
    await tester.until(() => shade.shown.length == 2);
    expect(shade.shown[_tea]!.says, ['bob: maya: tea?']);
    expect(shade.shown[_tea]!.channel, '#tea');

    values.of(Setting.muted, server: 'one', chat: '#tea').value = true;
    await tester.until(() => !shade.shown.containsKey(_tea));
    values.of(Setting.ignoreList).value = ['bob'];
    await tester.until(() => shade.shown.isEmpty);
    say(server, 'still there?');
    say(server, 'maya: hey', to: '#tea', by: 'eve');
    say(server, 'hi', by: 'eve');
    await tester.until(() => shade.shown.isNotEmpty);
    expect(shade.shown.keys, ['["one","eve"]']);

    values.of(Setting.showNotifications).value = false;
    await tester.until(() => shade.shown.isEmpty);
    await tester.leave();
  });

  testWidgets('a deleted message goes, and the one before it stays', (
    tester,
  ) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    await openOn(tester, server);
    say(server, 'one');
    say(server, 'two');
    await tester.until(() => shade.shown[_bob]?.says.length == 2);
    final sounds = shade.sounds;
    server.clients.last.say(':bob!u@h REDACT maya n2 :');
    await tester.until(() => shade.shown[_bob]!.says.length == 1);
    server.clients.last.say(':bob!u@h REDACT maya n1 :');
    await tester.until(() => shade.shown.isEmpty);
    expect(shade.sounds, sounds);
    await tester.leave();
  });

  testWidgets('the chat in front of the reader stays silent', (tester) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    void turn(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    addTearDown(() => turn(.resumed));
    turn(.resumed);
    await openOn(
      tester,
      server,
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = 'bob',
    );
    say(server, 'you see this');
    say(server, 'not this', by: 'eve');
    await tester.until(() => shade.shown.isNotEmpty);
    expect(shade.shown.keys, ['["one","eve"]']);
    turn(.inactive);
    say(server, 'nor this');
    await tester.until(() => shade.shown.containsKey(_bob));
    turn(.resumed);
    await tester.until(() => !shade.shown.containsKey(_bob));
    await tester.leave();
  });

  testWidgets('a start goes over what an earlier run left', (tester) async {
    final shade = NotificationShade(tester);
    const left = (
      channel: null,
      network: '',
      hidden: '',
      says: ['bob: read long ago'],
      note: null,
      about: '["one","bob",1,false,null]',
      canAnswer: true,
    );
    shade.shown.addAll({_bob: left, 'other': left});
    final tea = HistoryServer();
    tea.said.add((
      id: 'm1',
      time: DateTime.utc(2026, 3, 2),
      nick: 'bob',
      text: 'maya: long ago',
    ));
    await openOn(
      tester,
      await serverWith(tea),
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = '#tea',
    );
    await tester.until(() => said('long ago').evaluate().isNotEmpty);
    await tester.until(() => !shade.shown.containsKey(_bob));
    expect(shade.shown.keys, ['other']);
    expect(shade.sounds, 0);
    await tester.leave();
  });

  List<String> heard(ScriptedServer server, String command) => [
    for (final line in server.clients.last.heard)
      if (line.contains('$command ')) line.split('$command ').last,
  ];

  /// Without those that only ask.
  Iterable<String> marked(ScriptedServer server) =>
      heard(server, 'MARKREAD').where((mark) => mark.contains('timestamp='));

  testWidgets('an answer goes out and marks the chat as read', (tester) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    await openOn(tester, server);
    say(server, 'maya: tea?', to: '#tea');
    say(server, 'with milk', to: '#tea');
    await tester.until(() => shade.shown.isNotEmpty);
    final run = shade.press(_tea, answer: '//yes please');
    await tester.until(() => shade.shown.isEmpty);
    expect(await run, isTrue);
    expect(heard(server, 'PRIVMSG'), ['#tea :/yes please']);
    expect(marked(server), [contains('2026-04-01T00:00:01')]);

    say(server, 'more?');
    await tester.until(() => shade.shown.isNotEmpty);
    expect(await shade.press(_bob, id: 'later'), isTrue);
    expect(shade.shown, isEmpty);
    expect(marked(server), hasLength(2));
    await tester.leave();
  });

  testWidgets('an answer goes out over a new link when the old one is gone', (
    tester,
  ) async {
    final shade = NotificationShade(tester);
    final lost = <ScriptedClient>{};
    final server = await serverWith(HistoryServer(), lost: lost);
    await openOn(tester, server);
    say(server, 'maya: tea?', to: '#tea');
    await tester.until(() => shade.shown.isNotEmpty);
    lost.add(server.clients.single);
    final run = shade.press(_tea, answer: 'yes');
    expect(await run, isTrue);
    expect(server.clients, hasLength(2));
    expect(server.clients.first.heard.join(), isNot(contains('PRIVMSG')));
    expect(heard(server, 'PRIVMSG'), ['#tea yes']);
    await tester.leave();
  });

  testWidgets('an answer that has to wait stays in the draft', (tester) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    final values = await openOn(tester, server);
    say(server, 'hello');
    await tester.until(() => shade.shown.isNotEmpty);
    final drafts = tester
        .state<ObbyAppState>(find.byType(ObbyApp))
        .startup!
        .drafts;
    for (final (text, about) in [
      ('they encrypt and we would not', '["one","bob",1,true,null]'),
      ('/msg NickServ identify secret', null),
    ]) {
      final isDone = shade.press(
        _bob,
        answer: text,
        about: about,
        id: '$about',
      );
      expect(await isDone, isTrue);
      expect(
        shade.shown[_bob]!.note,
        'Not sent. Open the chat and write it again',
      );
      expect(shade.shown[_bob]!.says, ['bob: hello']);
      expect(drafts.read('one', 'bob').text, contains(text));
      await values.file.save();
      expect('${values.file.content}', isNot(contains(text)));
    }
    expect(heard(server, 'PRIVMSG'), isEmpty);
    await tester.leave();
  });

  testWidgets('a press without a window comes, answers and leaves', (
    tester,
  ) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    final other = await serverWith(HistoryServer());
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) {
          turnOn(values);
          saveServer(values, 'two', port: other.port, channels: ['#tea']);
          values.of(Setting.allowsPlainText, server: 'two').value = true;
          values.of(Setting.openChat, server: 'one').value = 'bob';
        },
      ),
      hasWindow: false,
    );
    final isDone = shade.press(
      _bob,
      about: '["one","bob",1,false,null]',
      answer: 'on my way',
    );
    expect(await isDone, isTrue);
    expect(heard(server, 'PRIVMSG'), ['bob :on my way']);
    expect(server.clients.single.heard.last, startsWith('QUIT'));
    expect(other.clients, isEmpty);

    void turn(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    addTearDown(() => turn(.resumed));
    turn(.hidden);
    turn(.inactive);
    await tester.until(
      () => server.clients.length == 2 && hasJoined(server, '#tea'),
    );
    await tester.until(() => hasJoined(other, '#tea'));
    // After what we said just now.
    start = DateTime.timestamp();
    say(server, 'hello');
    await tester.until(() => said('hello').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(marked(server), isEmpty);
    turn(.resumed);
    await tester.until(() => marked(server).isNotEmpty);
    await tester.leave();
  });

  testWidgets('a press opens the message', (tester) async {
    final shade = NotificationShade(tester);
    final server = await serverWith(HistoryServer());
    final presses = StreamController<NotifiedChat>();
    final values = await openOn(tester, server, pressedChats: presses.stream);
    say(server, 'maya: here it is', to: '#tea');
    for (var i = 0; i < 80; i++) {
      say(server, 'and on it goes $i', to: '#tea');
    }
    await tester.until(() => shade.shown.isNotEmpty);
    presses
      ..add((server: 'gone', chat: '#tea'))
      ..add((server: 'one', chat: '#tea'));
    await tester.until(() => said('here it is').evaluate().isNotEmpty);
    expect(values.of(Setting.openChat, server: 'one').value, '#tea');
    await tester.leave();
  });
}
