import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';
import 'notification_shade.dart';

const _tea = '["one","#tea"]';
const _bob = '["one","bob"]';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Future<ScriptedServer> serverWith(HistoryServer tea) => ScriptedServer.start(
    offers: '${HistoryServer.offers} draft/read-marker draft/message-redaction',
    answer: (client, line) {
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
  setUp(() => number = 0);
  void say(
    ScriptedServer server,
    String text, {
    String to = 'maya',
    String by = 'bob',
  }) {
    final time = DateTime.utc(2026, 4).add(Duration(seconds: ++number));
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
    final (:channel, :network, :hidden, :says) = shade.shown[_bob]!;
    expect(says, ['bob: are you here?']);
    expect(channel, isNull);
    expect(network, 'Tea House');
    expect(hidden, 'New message');
    say(server, 'x' * 1200);
    await tester.until(() => shade.shown[_bob]!.says.length == 2);
    expect(shade.shown[_bob]!.says.last, 'bob: ${'x' * 1000}');
    expect(shade.sounds, 2);
    server.clients.last.say(
      ':irc.test MARKREAD bob timestamp=2026-05-01T00:00:00.000Z',
    );
    await tester.until(() => shade.shown.isEmpty);
    expect(shade.sounds, 2);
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
    expect(shade.sounds, 2);

    values.of(Setting.muted, server: 'one', chat: '#tea').value = true;
    await tester.until(() => !shade.shown.containsKey(_tea));
    values.of(Setting.ignoreList).value = ['bob'];
    await tester.until(() => shade.shown.isEmpty);
    say(server, 'still there?');
    say(server, 'maya: hey', to: '#tea', by: 'eve');
    say(server, 'hi', by: 'eve');
    await tester.until(() => shade.shown.isNotEmpty);
    expect(shade.shown.keys, ['["one","eve"]']);
    expect(shade.sounds, 3);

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
    );
    shade.shown.addAll({_bob: left, '["two","bob"]': left, 'other': left});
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
    expect(shade.shown.keys, ['["two","bob"]', 'other']);
    expect(shade.sounds, 0);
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
      ..add(const NotifiedChat('gone', '#tea'))
      ..add(const NotifiedChat('one', '#tea'));
    await tester.until(() => said('here it is').evaluate().isNotEmpty);
    expect(values.of(Setting.openChat, server: 'one').value, '#tea');
    await tester.leave();
  });
}
