import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/session.dart';

import 'engine_fixture.dart';
import 'scripted_server.dart';

/// The first retry after a lost link comes within this time.
const _untilRetry = Duration(seconds: 3);

void main() {
  setUpAll(drawFrames);

  Future<void> untilLeft(Session session) => session.state.until(
    (state) => state.phase == ConnectionPhase.disconnected,
    patience: const Duration(seconds: 5),
  );

  // The reader leaves while the server is at this line, and the link may break
  // at the same moment.
  for (final line in ['CAP LS', 'USER', 'JOIN']) {
    for (final breaks in [false, true]) {
      test(
        'leaves at $line${breaks ? ' while the link breaks' : ''}',
        () async {
          late final Connections connections;
          var hasLeft = false;
          final server = await ScriptedServer.start(
            answer: (client, heard) {
              if (hasLeft || !heard.startsWith(line)) return false;
              hasLeft = true;
              connections['one']!.disconnect();
              if (breaks) unawaited(client.hangUp());
              return true;
            },
          );
          final phone = await Phone.start()
            ..addServer('one', port: server.port, channels: ['#tea']);
          connections = await phone.connect();
          final session = connections['one']!;
          await soon(() => hasLeft);
          await untilLeft(session);
          await Future<void>.delayed(_untilRetry);
          expect(session.state.value.phase, ConnectionPhase.disconnected);
          expect(session.problem.value, isNull);
          expect(server.clients, hasLength(1));
          await connections.forget('one');
        },
      );
    }
  }

  for (final isOn in [true, false]) {
    test('never dials a server again that was forgotten, '
        '${isOn ? 'on' : 'off'}', () async {
      final server = await ScriptedServer.start();
      final phone = await Phone.start()
        ..addServer('one', port: server.port);
      phone.values.of(Setting.isEnabled, server: 'one').value = isOn;
      final connections = await phone.connect();
      if (!isOn) connections['one']!.connect();
      await connections.forget('one');
      final visits = server.clients.length;
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(server.clients, hasLength(visits));
      expect(visits, lessThan(2));
    });
  }

  test('leaves a server that does not let go', () async {
    final server = await ScriptedServer.start(
      answer: (_, line) => line.startsWith('QUIT'),
    );
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    phone.values.of(Setting.quitMessage).value = 'off to bed';
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.disconnect();
    await untilLeft(session);
    expect(server.clients.single.heard, contains('QUIT :off to bed'));
  });

  test('leaves a server that never finishes its greeting', () async {
    final sockets = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(sockets.close);
    final joined = <Socket>[];
    sockets.listen(joined.add);
    final phone = await Phone.start()
      ..addServer('one', port: sockets.port, isSecure: true);
    final connections = await phone.connect();
    await soon(() => joined.isNotEmpty);
    connections['one']!.disconnect();
    await connections.forget('one').timeout(const Duration(seconds: 5));
    await Future<void>.delayed(_untilRetry);
    expect(joined, hasLength(1));
  });

  test('comes back when the reader changes their mind at once', () async {
    final server = await ScriptedServer.start();
    final phone = await Phone.start()
      ..addServer('one', port: server.port);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session
      ..disconnect()
      ..connect();
    await soon(() => server.clients.length == 2);
    await session.untilRegistered();
    await Future<void>.delayed(_untilRetry);
    expect(session.state.value.phase, ConnectionPhase.registered);
    expect(server.clients, hasLength(2));
  });
}
