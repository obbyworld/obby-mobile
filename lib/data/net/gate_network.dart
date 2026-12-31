import 'dart:async';
import 'dart:io';

import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/data/net/public_address.dart';

const _mostAttempts = 4;

/// How the gate reaches a host: it looks the name up once, checks every
/// address it got, and connects to one of exactly those.
final class GateNetwork {
  const new({
    this.lookup = InternetAddress.lookup,
    this.dial = _dial,
    this.certificates,
  });

  final Future<List<InternetAddress>> Function(String host) lookup;
  final Future<Socket> Function(InternetAddress address, int port) dial;

  /// The authorities to trust, or null for the ones of the system.
  final SecurityContext? certificates;

  static Future<Socket> _dial(InternetAddress address, int port) =>
      Socket.connect(address, port, timeout: const Duration(seconds: 3));

  /// Whether every address of [host] is on the internet, for one that somebody
  /// else will send to. Not while we cannot look it up.
  Future<bool> isPublic(String host) async {
    try {
      return (await lookup(host)).every(isPublicAddress);
    } on SocketException {
      return false;
    }
  }

  /// A client that sends nothing about the app, the reader or their language.
  HttpClient newClient({
    required bool allowsPrivate,
    required Duration connectTimeout,
  }) => newGateHttpClient()
    ..findProxy = null
    ..userAgent = null
    ..autoUncompress = false
    ..maxConnectionsPerHost = 2
    ..connectionTimeout = connectTimeout
    ..connectionFactory = (uri, _, _) async {
      final connection = _Connection();
      // The client listens a moment later, when a refusal may already be there.
      final socket = _open(uri, connection, allowsPrivate: allowsPrivate)
        ..ignore();
      return ConnectionTask.fromSocket(socket, connection.close);
    };

  Future<Socket> _open(
    Uri uri,
    _Connection connection, {
    required bool allowsPrivate,
  }) async {
    final addresses = await lookup(uri.host);
    if (!allowsPrivate && !addresses.every(isPublicAddress)) {
      throw const GateException(GateFailure.refusedAddress);
    }
    final socket = await _dialFirst(addresses, uri.port, connection);
    if (!uri.isScheme('https')) return socket;
    // The certificate has to name the host of the link, since the socket only
    // knows a number.
    return await SecureSocket.secure(
      socket,
      host: uri.host,
      context: certificates,
    );
  }

  Future<Socket> _dialFirst(
    List<InternetAddress> addresses,
    int port,
    _Connection connection,
  ) async {
    SocketException? lastFailure;
    for (final address in addresses.take(_mostAttempts)) {
      connection.throwIfClosed();
      try {
        return connection.hold(await dial(address, port));
      } on SocketException catch (failure) {
        lastFailure = failure;
      }
    }
    throw lastFailure ?? const SocketException('No address');
  }
}

/// A connection attempt that can be given up while it is still being made.
class _Connection {
  Socket? _socket;
  bool _isClosed = false;

  void close() {
    _isClosed = true;
    _socket?.destroy();
  }

  void throwIfClosed() {
    if (_isClosed) throw const SocketException('Connection given up');
  }

  Socket hold(Socket socket) {
    if (_isClosed) socket.destroy();
    throwIfClosed();
    return _socket = socket;
  }
}
