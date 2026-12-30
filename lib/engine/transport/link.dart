import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:obby_mobile/data/links/host_name.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';

const Duration _patience = Duration(seconds: 15);

/// More than the longest line a server may send, tags included.
const int _longestFrame = 16 * 1024;

const _binaryProtocol = 'binary.ircv3.net';
const _textProtocol = 'text.ircv3.net';

/// An open connection to a server: bytes in, bytes out.
final class Link {
  new _({required this.incoming, required this.write, required this.close});

  /// Throws an [IOException] or a [TimeoutException] when nobody answers,
  /// [BadAddress] when nobody can, and [UntrustedCertificate] before anything
  /// was sent to a server we cannot trust.
  static Future<Link> open(Endpoint endpoint) async {
    final Endpoint(:host, :port, :webSocketPath) = endpoint;
    if (asciiHost(host) == null || port < 1 || port > 65535) {
      throw const BadAddress();
    }
    return webSocketPath.isEmpty
        ? await _openSocket(endpoint)
        : await _openWebSocket(endpoint);
  }

  final Stream<List<int>> incoming;

  /// Takes one whole line.
  final void Function(List<int> line) write;

  /// Sends what is still waiting for a moment, then hangs up.
  final void Function() close;

  static Future<Link> _openSocket(Endpoint endpoint) async {
    final socket = await _connect(endpoint);
    // A write that fails also ends the incoming stream, where we hear of it.
    socket.done.ignore();
    return Link._(
      incoming: socket,
      write: socket.add,
      close: () => socket
          .flush()
          .timeout(const Duration(seconds: 2))
          .whenComplete(socket.destroy)
          .ignore(),
    );
  }

  static Future<Link> _openWebSocket(Endpoint endpoint) async {
    final http = newGateHttpClient()
      ..findProxy = null
      ..userAgent = null
      // Every request goes to the address of the reader, a redirect included.
      ..connectionFactory = (_, _, _) async =>
          ConnectionTask.fromSocket(_connect(endpoint)..ignore(), () {});
    try {
      final address = Uri(
        scheme: endpoint.isSecure ? 'wss' : 'ws',
        host: endpoint.host,
        port: endpoint.port,
        path: endpoint.webSocketPath,
      );
      final socket = await WebSocket.connect(
        '$address',
        protocols: [_binaryProtocol, _textProtocol],
        compression: CompressionOptions.compressionOff,
        customClient: http,
        maxPayloadLength: _longestFrame,
      ).timeout(_patience * 2);
      return Link._(
        incoming: socket.map(_lineOf),
        write: (line) => _writeFrame(socket, line),
        close: () => socket.close().ignore(),
      );
    } finally {
      http.close(force: true);
    }
  }

  static Uint8List _lineOf(Object? frame) => Uint8List.fromList([
    ...frame is String ? utf8.encode(frame) : frame! as List<int>,
    ..._lineEnd,
  ]);

  static void _writeFrame(WebSocket socket, List<int> line) {
    if (socket.readyState != WebSocket.open) return;
    final text = line.sublist(0, line.length - _lineEnd.length);
    if (socket.protocol == _binaryProtocol) {
      socket.add(text);
    } else {
      socket.addUtf8Text(text);
    }
  }

  static final Uint8List _lineEnd = utf8.encode('\r\n');

  static Future<Socket> _connect(Endpoint endpoint) async {
    final socket = await Socket.connect(
      endpoint.host,
      endpoint.port,
      timeout: _patience,
    );
    if (!endpoint.isSecure) return socket;

    var isTrusted = true;
    final securing = SecureSocket.secure(
      socket,
      host: endpoint.host,
      // This may be called for another certificate of the chain, so we look at
      // the server's own one below, before we use the socket.
      onBadCertificate: (_) {
        isTrusted = false;
        return true;
      },
    );
    final SecureSocket secured;
    try {
      secured = await securing.timeout(_patience);
    } on TimeoutException {
      securing.then((late) => late.destroy()).ignore();
      rethrow;
    }
    if (isTrusted) return secured;
    final found = _describe(endpoint, secured.peerCertificate!);
    if (found.id == endpoint.acceptedCertificate) return secured;
    secured.destroy();
    throw found;
  }

  static UntrustedCertificate _describe(
    Endpoint endpoint,
    X509Certificate certificate,
  ) {
    final fingerprint = '${sha256.convert(certificate.der)}';
    return UntrustedCertificate(
      id: endpoint.certificateId(fingerprint),
      fingerprint: fingerprint,
      subject: certificate.subject,
      issuer: certificate.issuer,
      validFrom: certificate.startValidity,
      validUntil: certificate.endValidity,
    );
  }
}
