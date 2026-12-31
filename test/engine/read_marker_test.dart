import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';

import '../data/db/history_fixture.dart';
import 'engine_fixture.dart';
import 'scripted_server.dart';

void main() {
  setUpAll(drawFrames);

  /// How the history counts what is unread in #tea.
  Future<ChatSummary> tea(Phone phone, Session session) async {
    final network = session.keyOf('').network;
    final chats = await phone.disk.read.summaries(network);
    return chats.singleWhere((chat) => chat.target == '#tea');
  }

  Future<ReadMarkerAt> untilRead(Session session) async {
    bool isRead(TargetSummary chat) => chat.readMarker is ReadMarkerAt;
    final chats = await session.targets.until((chats) => chats.any(isRead));
    return chats.singleWhere(isRead).readMarker as ReadMarkerAt;
  }

  test('a channel nobody read starts now, for every session', () async {
    final asked = <String>[];
    String? marker;
    // The clock of the server is far from ours.
    var joins = 1;
    final server = await ScriptedServer.start(
      offers: 'sasl=PLAIN draft/read-marker',
      answer: (client, line) {
        if (answerRegistration(client, line)) {
          if (line != 'AUTHENTICATE PLAIN') {
            client.say(':irc.test 900 ada ada!u@h ada :Logged in');
          }
          return true;
        }
        switch (line.split(' ')) {
          case ['JOIN', final channel]:
            client
              ..say(
                '@time=1970-01-01T00:00:0${++joins}.000Z '
                ':${client.nick}!u@h JOIN $channel',
              )
              ..say(':irc.test MARKREAD $channel ${marker ?? '*'}');
          case ['MARKREAD', final chat, final time]:
            asked.add('$chat $time');
            marker ??= time;
            client.say(':irc.test MARKREAD $chat $marker');
          default:
            return false;
        }
        return true;
      },
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea'])
      ..addServer('two', port: server.port, channels: ['#tea']);
    phone.values.of(Setting.host, server: 'two').value = '127.0.0.1';
    for (final id in ['one', 'two']) {
      phone.values.of(Setting.allowsPlainText, server: id).value = true;
      phone.values.of(Setting.account, server: id).value = 'ada';
      phone.values.of(Setting.isEnabled, server: id).value = id == 'one';
      await phone.savePassword(id, 'hunter2');
      await phone.disk.save(
        [
          said('old', at: 1000),
          // The second session has seen less than the first.
          if (id == 'one') said('newer', at: 2000),
        ],
        chat: (network: networkOf(phone.values, id), target: '#tea'),
      );
    }

    final connections = await phone.connect();
    final (one, two) = (connections['one']!, connections['two']!);
    expect((await untilRead(one)).timeMs, 2000);
    await soon(() => asked.isNotEmpty);
    two.connect();
    expect((await untilRead(two)).timeMs, 2000);
    server.clients.last.say(':bob!u@h PRIVMSG #tea :hello');
    await two.untilSaved('#tea', (texts) => texts.contains('hello'));
    for (final (session, unread) in [(one, 0), (two, 1)]) {
      final chat = await tea(phone, session);
      expect((chat.readMs, chat.unread), (2000, unread));
    }
    expect(asked, ['#tea timestamp=1970-01-01T00:00:02.000Z']);
  });

  test('a server without markers has the same rule', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final before = DateTime.now().millisecondsSinceEpoch;
    var session = (await phone.connect())['one']!;
    final ReadMarkerAt(:timeMs) = await untilRead(session);
    expect(timeMs, greaterThanOrEqualTo(before));

    server.clients.last
      ..say(':bob!u@h PRIVMSG ada :only for you')
      ..say('@time=2100-01-01T00:00:00.000Z :bob!u@h PRIVMSG #tea :hello');
    await session.untilSaved('#tea', (texts) => texts.contains('hello'));
    expect((await tea(phone, session)).readMs, timeMs);
    session = (await phone.restart())['one']!;
    await session.untilRegistered();
    expect((await untilRead(session)).timeMs, timeMs);
    expect((await tea(phone, session)).unread, 1);
    final bob = session.targets.value.singleWhere((it) => it.name == 'bob');
    expect(bob.readMarker, isNot(isA<ReadMarkerAt>()));
  });
}
