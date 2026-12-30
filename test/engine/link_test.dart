import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/engine/transport/link.dart';

import 'scripted_server.dart';

Endpoint endpointOf(
  ScriptedServer server, {
  bool isSecure = false,
  String webSocketPath = '',
  String accepted = '',
}) => Endpoint(
  host: 'localhost',
  port: server.port,
  isSecure: isSecure,
  webSocketPath: webSocketPath,
  acceptedCertificate: accepted,
);

Future<UntrustedCertificate> refusalOf(Endpoint endpoint) async {
  try {
    await (await Link.open(endpoint)).close();
  } on UntrustedCertificate catch (refused) {
    return refused;
  }
  fail('the certificate was trusted');
}

/// Sends a line both ways.
Future<void> expectTalk(Endpoint endpoint) async {
  final link = await Link.open(endpoint);
  link.write(utf8.encode('PING ünï\r\n'));
  final answer = await link.incoming
      .map(utf8.decode)
      .firstWhere((text) => text.contains('PONG'));
  expect(answer, ':irc.test PONG irc.test ünï\r\n');
  await link.close();
}

void main() {
  setUpAll(installNetworkGuard);
  tearDownAll(() => HttpOverrides.global = null);

  for (final path in ['', '/irc?token=b%20c']) {
    final kind = path.isEmpty ? 'a socket' : 'a websocket';

    Future<ScriptedServer> start({SecurityContext? identity, int port = 0}) =>
        ScriptedServer.start(
          port: port,
          identity: identity,
          speaksWebSocket: path.isNotEmpty,
        );

    test('$kind says goodbye before it hangs up', () async {
      final server = await start(identity: newIdentity());
      Endpoint endpoint([String accepted = '']) => endpointOf(
        server,
        isSecure: true,
        webSocketPath: path,
        accepted: accepted,
      );
      final refused = await refusalOf(endpoint());
      final link = await Link.open(endpoint(refused.id));
      link.write(utf8.encode('QUIT :bye\r\n'));
      await link.close();
      expect(server.clients.last.heard, ['QUIT :bye']);
    });

    test('$kind carries whole lines both ways', () async {
      final server = await start();
      await expectTalk(endpointOf(server, webSocketPath: path));
      expect(server.asked, path);
    });

    test('$kind says nothing to a server with a bad certificate', () async {
      final server = await start(identity: newIdentity());
      final refused = await refusalOf(
        endpointOf(server, isSecure: true, webSocketPath: path),
      );
      expect(refused.fingerprint, hasLength(64));
      expect(refused.subject, contains('localhost'));
      await pumpEventQueue();
      expect(server.clients.expand((client) => client.heard), isEmpty);
    });

    test('$kind takes the one certificate the reader accepted', () async {
      final server = await start(identity: newIdentity());
      final asked = endpointOf(server, isSecure: true, webSocketPath: path);
      final refused = await refusalOf(asked);
      final accepted = endpointOf(
        server,
        isSecure: true,
        webSocketPath: path,
        accepted: refused.id,
      );
      await expectTalk(accepted);

      await server.stop();
      final changed = await start(identity: newIdentity(), port: server.port);
      expect((await refusalOf(accepted)).id, isNot(refused.id));
      expect(changed.clients.expand((client) => client.heard), isEmpty);
    });
  }

  test(
    'a certificate accepted for one address is refused at another',
    () async {
      final server = await ScriptedServer.start(identity: newIdentity());
      final refused = await refusalOf(endpointOf(server, isSecure: true));
      final again = await refusalOf(
        Endpoint(
          host: '127.0.0.1',
          port: server.port,
          acceptedCertificate: refused.id,
        ),
      );
      expect(again.fingerprint, refused.fingerprint);
    },
  );

  for (final path in ['', '/']) {
    for (final (host, port) in [
      ('', 6667),
      ('a b', 6667),
      ('a/b', 6667),
      ('a%b', 6667),
      ('[::1', 6667),
      ('localhost', -1),
      ('localhost', 0),
      ('localhost', 70000),
    ]) {
      test('nobody can dial "$host" at $port$path', () async {
        await expectLater(
          Link.open(
            Endpoint(
              host: host,
              port: port,
              isSecure: false,
              webSocketPath: path,
            ),
          ),
          throwsA(isA<BadAddress>()),
        );
      });
    }
  }

  for (final protocol in ['binary.ircv3.net', 'text.ircv3.net']) {
    test('a websocket speaks $protocol when the server picks it', () async {
      final server = await ScriptedServer.start(
        speaksWebSocket: true,
        webSocketProtocol: protocol,
      );
      await expectTalk(endpointOf(server, webSocketPath: '/'));
    });
  }

  test('an endless websocket message ends the link', () async {
    final server = await ScriptedServer.start(
      speaksWebSocket: true,
      answer: (client, line) {
        client.say('x' * 100000);
        return true;
      },
    );
    final link = await Link.open(endpointOf(server, webSocketPath: '/'));
    link.write(utf8.encode('PING x\r\n'));
    await link.incoming.handleError((Object _) {}).drain<void>();
  });

  test('a redirect cannot lead to another host', () async {
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => other.close(force: true));
    var visits = 0;
    other.listen((request) {
      visits++;
      unawaited(request.response.close());
    });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      unawaited(
        request.response.redirect(Uri.parse('http://localhost:${other.port}/')),
      );
    });
    await expectLater(
      Link.open(
        Endpoint(
          host: 'localhost',
          port: server.port,
          isSecure: false,
          webSocketPath: '/',
        ),
      ),
      throwsA(isA<IOException>()),
    );
    expect(visits, 0);
  });

  test('a server that is not there is an error', () async {
    final server = await ScriptedServer.start();
    await server.stop();
    await expectLater(
      Link.open(endpointOf(server)),
      throwsA(isA<IOException>()),
    );
  });
}
