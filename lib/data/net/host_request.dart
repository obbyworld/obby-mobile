part of 'gate.dart';

/// Where a server takes files, as it told us.
sealed class FileHost {
  new(String address) : _uri = Uri.parse(address);

  final Uri _uri;

  Uri get _target;

  /// The same rules as for an address in a message, and the server has to have
  /// named it.
  bool _isAllowed(GateContext context) => switch (ChatLink.parse('$_uri')) {
    final WebLink link =>
      _isSafe(link, context) && context._trusts(link.contactUri),
    _ => false,
  };
}

/// Serves the people that the server knows. Each request has a token of its
/// own.
final class TokenHost extends FileHost {
  new(super.address, this._token);

  /// Null when the server gave none.
  final Future<Secret?> Function() _token;

  /// The addresses of its services start with the one that the server gave us.
  Uri _at(String path) =>
      Uri.parse('${'$_uri'.replaceFirst(RegExp(r'/+$'), '')}$path');

  @override
  Uri get _target => _at('/upload');
}

/// Takes a file from everybody.
final class OpenHost extends FileHost {
  new(super.address);

  @override
  Uri get _target => _uri;
}

/// What a host said, also when it refused.
typedef HostAnswer = ({int status, String text});
typedef HostBody = ({String mimeType, List<int> bytes});

const int _mostAnswer = 64 * _kilobyte;

/// Sends one request to a service of [host], under the names in [path]. It
/// follows no redirect, since the next address would get the token as well.
///
/// Returns null when there was no token or no text that we can read.
Future<HostAnswer?> askHost(
  Gate gate,
  TokenHost host,
  GateContext context, {
  required List<String> path,
  String method = 'GET',
  HostBody? body,
  bool needsToken = true,
}) async {
  final leadsElsewhere = path.any(
    (name) => const ['', '.', '..'].contains(name),
  );
  if (leadsElsewhere || !host._isAllowed(context)) return null;
  final token = needsToken ? await host._token() : null;
  if (needsToken && token == null) return null;
  final client = gate._newClient(
    allowsPrivate: context._allowsPrivate(host._uri),
  );
  try {
    return await _ask(
      client,
      method,
      host._at('/${path.map(Uri.encodeComponent).join('/')}'),
      token,
      body,
    ).timeout(
      body == null ? gate.times.firstByte : gate.times.uploadAnswer,
      onTimeout: () => null,
    );
  } on GateException {
    return null;
  } on IOException {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<HostAnswer?> _ask(
  HttpClient client,
  String method,
  Uri address,
  Secret? token,
  HostBody? body,
) async {
  final request = await client.openUrl(method, address);
  _tellNothing(request);
  if (token != null) _authorize(request, token);
  if (body case (:final mimeType, :final bytes)) {
    request
      ..headers.set(HttpHeaders.contentTypeHeader, mimeType)
      ..contentLength = bytes.length
      ..add(bytes);
  }
  final response = await request.close();
  final text = await _textOf(response);
  return text == null ? null : (status: response.statusCode, text: text);
}

void _tellNothing(HttpClientRequest request) => request
  ..followRedirects = false
  ..headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0')
  ..headers.set(HttpHeaders.acceptHeader, '*/*')
  ..headers.set(HttpHeaders.acceptEncodingHeader, 'identity');

void _authorize(HttpClientRequest request, Secret token) => request.headers.set(
  HttpHeaders.authorizationHeader,
  'Bearer ${token.reveal()}',
);

Object? _jsonIn(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// Null when it is too long or no text.
Future<String?> _textOf(HttpClientResponse response) async {
  final bytes = BytesBuilder(copy: false);
  await for (final part in response) {
    bytes.add(part);
    if (bytes.length > _mostAnswer) return null;
  }
  try {
    return utf8.decode(bytes.takeBytes());
  } on FormatException {
    return null;
  }
}
