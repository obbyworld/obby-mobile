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

const int _mostAnswer = 64 * _kilobyte;

void _authorize(HttpClientRequest request, Secret token) {
  final words = token.reveal();
  if (!RegExp(r'^[\x21-\x7e]+$').hasMatch(words)) {
    throw const UploadException(UploadFailure.badAnswer);
  }
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $words');
}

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
