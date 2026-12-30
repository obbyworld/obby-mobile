import 'dart:io';

/// Writes down every connection Dart code opens in this isolate, wherever it
/// goes, and lets it through.
final class NetworkWatch {
  new() {
    HttpOverrides.global = _HttpWatch(attempts);
    IOOverrides.global = _SocketWatch(attempts);
  }

  final attempts = <String>[];
  final HttpOverrides? _http = HttpOverrides.current;

  void stop() {
    HttpOverrides.global = _http;
    IOOverrides.global = null;
  }
}

final class _HttpWatch extends HttpOverrides {
  new(this.attempts);

  final List<String> attempts;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts.add('http client');
    return super.createHttpClient(context);
  }
}

final class _SocketWatch extends IOOverrides {
  new(this.attempts);

  final List<String> attempts;

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    attempts.add('socket to $host:$port');
    return super.socketConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
      timeout: timeout,
    );
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) {
    attempts.add('socket to $host:$port');
    return super.socketStartConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
    );
  }
}
