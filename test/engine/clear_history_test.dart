import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/engine/connections.dart';

import 'engine_fixture.dart';
import 'scripted_server.dart';

void main() {
  setUpAll(drawFrames);

  test('what waits to be saved does not come back after clearing', () async {
    late final Connections connections;
    final cleared = Completer<bool>();
    final server = await ScriptedServer.start(
      answer: (_, line) {
        final hasReadAll = line.contains('PONG') && line.contains('all');
        if (hasReadAll) cleared.complete(connections.clearHistory());
        return hasReadAll;
      },
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    connections = await phone.connect();
    final session = connections['one']!;
    await soon(
      () => server.clients.any((client) => client.heard.contains('JOIN #tea')),
    );
    final client = server.clients.last;
    for (var i = 0; i < 1000; i++) {
      client.say(':bob!u@h PRIVMSG #tea :zanzibar $i');
    }
    client.say('PING :all');
    expect(await cleared.future, isTrue);
    expect(session.clearings.value, 1);

    client.say(':bob!u@h PRIVMSG #tea :a new start');
    Future<int> found(String text) async =>
        (await session.search(HistorySearch(text: text))).hits.length;
    while (await found('start') == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(await found('zanzibar'), 0);
  });
}
