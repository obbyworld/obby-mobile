import 'package:obby_mobile/data/links/host_name.dart';

typedef TypedAddress = ({
  String host,

  /// These are null when the reader only typed a host.
  int? port,
  bool? isSecure,

  /// Empty for a connection without WebSocket.
  String webSocketPath,
});

/// The server a reader means with a host, a host and port, or a full address
/// such as `wss://irc.example.org/socket`. Null when it is none of these, or
/// has a query, which often holds a secret that we could not save as one.
TypedAddress? typedAddress(String text) {
  final typed = text.trim();
  if (asciiHost(typed) case final host?) {
    return (host: host, port: null, isSecure: null, webSocketPath: '');
  }
  final hasScheme = typed.contains('://');
  final uri = Uri.tryParse(hasScheme ? typed : 'ircs://$typed');
  final host = uri == null || uri.userInfo.isNotEmpty
      ? null
      : asciiHost(uri.host);
  if (host == null || uri!.hasQuery || uri.hasPort && !isPort(uri.port)) {
    return null;
  }
  if (!hasScheme) {
    return uri.hasPort && uri.path.isEmpty
        ? (host: host, port: uri.port, isSecure: null, webSocketPath: '')
        : null;
  }
  final webSocketPath = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
  return switch (uri.scheme) {
    'ircs' => (
      host: host,
      port: uri.hasPort ? uri.port : 6697,
      isSecure: true,
      webSocketPath: '',
    ),
    'irc' => (
      host: host,
      port: uri.hasPort ? uri.port : 6667,
      isSecure: false,
      webSocketPath: '',
    ),
    'wss' => (
      host: host,
      port: uri.hasPort ? uri.port : 443,
      isSecure: true,
      webSocketPath: webSocketPath,
    ),
    'ws' => (
      host: host,
      port: uri.hasPort ? uri.port : 80,
      isSecure: false,
      webSocketPath: webSocketPath,
    ),
    _ => null,
  };
}

bool isPort(int number) => number > 0 && number < 65536;
