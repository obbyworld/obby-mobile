import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A certificate for `localhost` that no system trusts.
///
/// The system refuses one that is valid for years, so we make it anew.
SecurityContext newIdentity({String host = 'localhost'}) {
  final folder = Directory.systemTemp.createTempSync('identity');
  try {
    final made = Process.runSync('openssl', [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2',
      '-subj', '/CN=$host',
      '-addext', 'subjectAltName=DNS:$host',
      '-addext', 'extendedKeyUsage=serverAuth',
      '-keyout', '${folder.path}/key.pem', '-out', '${folder.path}/cert.pem', //
    ]);
    if (made.exitCode != 0) throw StateError('openssl: ${made.stderr}');
    return SecurityContext()
      ..useCertificateChain('${folder.path}/cert.pem')
      ..usePrivateKey('${folder.path}/key.pem');
  } finally {
    folder.deleteSync(recursive: true);
  }
}

/// Lets everybody make an account named ada and log in to it.
bool answerRegistration(ScriptedClient client, String line) {
  final reply = switch (line.split(' ')) {
    ['REGISTER', ...] => 'REGISTER SUCCESS ada :Welcome',
    ['AUTHENTICATE', 'PLAIN'] => 'AUTHENTICATE +',
    ['AUTHENTICATE', _] => '903 ada :Logged in',
    _ => null,
  };
  if (reply != null) client.say(':irc.test $reply');
  return reply != null;
}

/// Plays an IRC server that knows none of the IRCv3 extensions, unless its
/// `answer` says something else first.
final class ScriptedServer {
  new _(this.port, this._offers, this._answer, this._stop);

  static Future<ScriptedServer> start({
    int port = 0,
    SecurityContext? identity,
    bool speaksWebSocket = false,
    String? webSocketProtocol,
    String? offers,
    bool stopsWithTest = true,
    bool Function(ScriptedClient client, String line)? answer,
  }) async {
    final host = InternetAddress.loopbackIPv4;
    late final ScriptedServer server;
    if (speaksWebSocket) {
      final http = identity == null
          ? await HttpServer.bind(host, port)
          : await HttpServer.bindSecure(host, port, identity);
      server = ScriptedServer._(
        http.port,
        offers,
        answer,
        () => http.close(force: true),
      );
      http.listen((request) async {
        server.asked = '${request.uri}';
        final socket = await WebSocketTransformer.upgrade(
          request,
          protocolSelector: webSocketProtocol == null
              ? null
              : (_) => webSocketProtocol,
        );
        server._welcome(
          socket.map(
            (frame) =>
                frame is String ? frame : utf8.decode(frame as List<int>),
          ),
          (line) => webSocketProtocol?.startsWith('binary') ?? false
              ? socket.add(utf8.encode(line))
              : socket.add(line),
          socket.close,
        );
      });
    } else {
      void welcome(Socket socket) {
        socket.done.ignore();
        server._welcome(
          socket
              .cast<List<int>>()
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
          (line) => socket.write('$line\r\n'),
          () async => socket.destroy(),
        );
      }

      if (identity == null) {
        final sockets = await ServerSocket.bind(host, port);
        server = ScriptedServer._(sockets.port, offers, answer, sockets.close);
        sockets.listen(welcome);
      } else {
        final sockets = await SecureServerSocket.bind(host, port, identity);
        server = ScriptedServer._(sockets.port, offers, answer, sockets.close);
        sockets.listen(welcome, onError: (Object _) {});
      }
    }
    if (stopsWithTest) {
      addTearDown(server.stop);
      addTearDown(
        () => printOnFailure(
          'port ${server.port} heard '
          '${[for (final client in server.clients) client.heard]}',
        ),
      );
    }
    return server;
  }

  final int port;

  /// The capabilities it has, or null when it does not know `CAP`.
  final String? _offers;
  final bool Function(ScriptedClient client, String line)? _answer;
  final Future<Object?> Function() _stop;
  final List<ScriptedClient> clients = [];

  /// The path and the query of the last WebSocket.
  String asked = '';

  Future<void> stop() async {
    await _stop();
    for (final client in clients) {
      await client.hangUp();
    }
  }

  void _welcome(
    Stream<String> lines,
    void Function(String line) say,
    Future<Object?> Function() hangUp,
  ) {
    final client = ScriptedClient._(say, hangUp, _offers);
    clients.add(client);
    var isSilent = true;
    lines
        .expand(_oneByOne)
        .listen(
          (line) {
            isSilent = false;
            client.heard.add(line);
            if (!(_answer?.call(client, line) ?? false)) client.answer(line);
          },
          onError: (Object _) {
            isSilent = false;
            unawaited(client.hangUp());
          },
          // Dart dials twice when the first try takes long, and drops one.
          onDone: () {
            if (isSilent && clients.length > 1) clients.remove(client);
          },
        );
  }
}

/// Takes a line that joins several channels as one line for each of them.
List<String> _oneByOne(String line) => switch (line.split(' ')) {
  ['JOIN', final channels, ...final keys] when channels.contains(',') => [
    for (final (i, channel) in channels.split(',').indexed)
      [
        'JOIN',
        channel,
        ?keys.firstOrNull?.split(',').elementAtOrNull(i),
      ].join(' '),
  ],
  _ => [line],
};

final class ScriptedClient {
  new _(this.say, this.hangUp, this._offers);

  final void Function(String line) say;
  final Future<Object?> Function() hangUp;
  final List<String> heard = [];
  final String? _offers;
  String nick = '*';

  void answer(String line) {
    final [command, ...params] = line.split(' ');
    switch (command) {
      case 'NICK':
        nick = params.first;
      case 'CAP' when _offers != null:
        switch (params) {
          case ['LS', ...]:
            say(':irc.test CAP * LS :$_offers');
          case ['REQ', ...final wanted]:
            say(':irc.test CAP * ACK ${wanted.join(' ')}');
          case _:
            _welcome();
        }
      case 'USER':
        if (_offers == null) _welcome();
      case 'JOIN':
        say(':$nick!u@h JOIN ${params.first}');
        say(':irc.test 353 $nick = ${params.first} :$nick bob');
        say(':irc.test 366 $nick ${params.first} :End');
      case 'MODE' when params.length == 1:
        say(':irc.test 324 $nick ${params.first} +nt');
      case 'WHO':
        say(':irc.test 315 $nick ${params.first} :End');
      case 'WHOIS' when params.first == nick:
        say(':irc.test 318 $nick $nick :End');
      case 'PING':
        say(':irc.test PONG irc.test $line'.replaceFirst('PING ', ''));
      case 'QUIT':
        unawaited(hangUp());
      default:
        say(':irc.test 421 $nick $command :Unknown command');
    }
  }

  void _welcome() {
    say(':irc.test 001 $nick :Welcome');
    say(':irc.test 005 $nick CASEMAPPING=ascii CHANTYPES=# :are supported');
    say(':irc.test 422 $nick :No message of the day');
  }
}
