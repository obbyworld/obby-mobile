import 'dart:async';
import 'dart:io';

import 'package:obby_mobile/data/net/gate_network.dart';

typedef CanaryRequest = ({String host, String path, HttpHeaders headers});

/// A server that plays every host of a chat and writes down who calls.
///
/// [network] sends each name to it, whatever the name is, with a certificate
/// for `*.example.test` and the host of the public server list. [plainOrigin]
/// and [secureOrigin] are its real addresses, for code that opens its own
/// connection.
final class Canary {
  new _(this._plain, this._secure, this._folder, this._certificates);

  static Future<Canary> start() async {
    final folder = await Directory.systemTemp.createTemp('canary');
    // The system refuses a certificate that is valid for years, so we make a
    // new one for each run.
    final made = await Process.run('openssl', [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2',
      '-subj', '/CN=example.test',
      '-addext',
      'subjectAltName=DNS:*.example.test,DNS:raw.githubusercontent.com',
      '-addext', 'extendedKeyUsage=serverAuth',
      '-keyout', '${folder.path}/key.pem', '-out', '${folder.path}/cert.pem', //
    ]);
    if (made.exitCode != 0) throw StateError('openssl: ${made.stderr}');
    final loopback = InternetAddress.loopbackIPv4;
    final identity = SecurityContext()
      ..useCertificateChain('${folder.path}/cert.pem')
      ..usePrivateKey('${folder.path}/key.pem');
    final canary = Canary._(
      await HttpServer.bind(loopback, 0),
      await HttpServer.bindSecure(loopback, 0, identity),
      folder,
      SecurityContext()..setTrustedCertificates('${folder.path}/cert.pem'),
    );
    for (final server in [canary._plain, canary._secure]) {
      server.defaultResponseHeaders.clear();
      server.listen(canary._answer);
    }
    return canary;
  }

  final HttpServer _plain;
  final HttpServer _secure;
  final Directory _folder;
  final SecurityContext _certificates;

  final requests = <CanaryRequest>[];
  final lookups = <String>[];
  final dialled = <InternetAddress>[];

  /// What a name resolves to. A second lookup may answer something else.
  List<InternetAddress> Function(String host) resolve = (_) => [
    InternetAddress('93.184.216.34'),
  ];

  FutureOr<void> Function(HttpRequest request) answer = (request) =>
      request.response.statusCode = HttpStatus.notFound;

  String get plainOrigin => 'http://127.0.0.1:${_plain.port}';
  String get secureOrigin => 'https://127.0.0.1:${_secure.port}';

  bool get heardNothing => requests.isEmpty && lookups.isEmpty;

  GateNetwork get network => GateNetwork(
    certificates: _certificates,
    lookup: (host) async {
      lookups.add(host);
      return resolve(host);
    },
    dial: (address, port) {
      dialled.add(address);
      final isPlain = port == _plain.port || port == 80;
      return Socket.connect(
        InternetAddress.loopbackIPv4,
        isPlain ? _plain.port : _secure.port,
      );
    },
  );

  void forget() {
    requests.clear();
    lookups.clear();
    dialled.clear();
  }

  Future<void> stop() async {
    await _plain.close(force: true);
    await _secure.close(force: true);
    await _folder.delete(recursive: true);
  }

  Future<void> _answer(HttpRequest request) async {
    requests.add((
      host: request.headers.host ?? '',
      path: '${request.uri}',
      headers: request.headers,
    ));
    try {
      await answer(request);
      await request.response.close();
    } on IOException {
      // The gate hangs up on an answer it refuses.
    }
  }
}
