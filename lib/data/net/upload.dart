part of 'gate.dart';

/// Where a server takes files, as it told us.
sealed class FileHost {
  new(String address) : _uri = Uri.parse(address);

  final Uri _uri;

  Uri get _target;

  /// The same rules as for an address in a message.
  bool _isAllowed(GateContext context) => switch (ChatLink.parse('$_uri')) {
    final WebLink link => _isSafe(link, context),
    _ => false,
  };
}

/// Takes a file from somebody the server knows. Each upload has a token of its
/// own.
final class TokenHost extends FileHost {
  new(super.address, this._token);

  final Future<Secret> Function() _token;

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

const HostLimits _unknownLimits = (mostBytes: null, endings: {});

/// What a host takes. Null and empty when it did not say so.
typedef HostLimits = ({int? mostBytes, Set<String> endings});

/// Where the file is now. The reader has to agree before we post an address
/// that is not on the host of the server.
typedef UploadedFile = ({String address, bool isOnHost});

enum UploadFailure {
  /// No route, a broken connection, or a host in trouble.
  unreachable,
  tooLarge,
  wrongType,

  /// The host wants no file from us.
  refused,

  /// It did not say where the file is, or named an address that we never open.
  badAnswer,

  /// Our copy of the file is gone.
  noFile,
  cancelled,
}

final class UploadException implements Exception {
  const new(this.failure);

  final UploadFailure failure;

  @override
  String toString() => 'UploadException(${failure.name})';
}

const int _mostAnswer = 64 * _kilobyte;

/// Sends one file to a host. It follows no redirect, since the next address
/// would get the file and the token as well.
final class Upload {
  new(
    Gate gate,
    this._host,
    GateContext context, {
    required this._file,
    required this._name,
    required this._mimeType,
    this._onProgress,
  }) : _context = context,
       _times = gate.times,
       _client = gate._newClient(
         allowsPrivate: context._allowsPrivate(_host._uri),
       );

  final FileHost _host;
  final GateContext _context;
  final GateTimes _times;
  final File _file;
  final String _name;
  final String _mimeType;
  final OnProgress? _onProgress;

  // It has a client of its own, so that ending it ends the connection.
  final HttpClient _client;
  final _stopped = Completer<Never>();
  Timer? _patience;

  void cancel() => _stop(UploadFailure.cancelled);

  void _stop(UploadFailure reason) {
    if (!_stopped.isCompleted) {
      _stopped.completeError(UploadException(reason));
    }
    _client.close(force: true);
  }

  /// Can be called once.
  Future<UploadedFile> run() async {
    _stopped.future.ignore();
    try {
      return await Future.any([_stopped.future, _run()]);
    } on FileSystemException {
      throw const UploadException(UploadFailure.noFile);
    } on GateException {
      throw const UploadException(UploadFailure.unreachable);
    } on IOException {
      throw const UploadException(UploadFailure.unreachable);
    } finally {
      _patience?.cancel();
      _client.close(force: true);
    }
  }

  Future<UploadedFile> _run() async {
    if (!_host._isAllowed(_context)) {
      throw const UploadException(UploadFailure.refused);
    }
    final length = await _file.length();
    final token = switch (_host) {
      TokenHost(:final _token) => await _token(),
      OpenHost() => null,
    };
    if (_stopped.isCompleted) return await _stopped.future;
    final request = await _client.postUrl(_host._target);
    final (head, tail) = _describe(request, token);
    request.contentLength = head.length + length + tail.length;
    final response = await _send(request, head, length, tail);
    return _addressIn(response, await _read(response));
  }

  /// Ends the upload when nothing moves for this long.
  void _waitAgain(Duration limit) {
    _patience?.cancel();
    if (_stopped.isCompleted) return;
    _patience = Timer(limit, () => _stop(UploadFailure.unreachable));
  }

  /// Sets the headers, and returns what goes before and after the file.
  (List<int>, List<int>) _describe(HttpClientRequest request, Secret? token) {
    final headers = request.headers
      ..set(HttpHeaders.userAgentHeader, 'Mozilla/5.0')
      ..set(HttpHeaders.acceptHeader, '*/*')
      ..set(HttpHeaders.acceptEncodingHeader, 'identity');
    request
      ..followRedirects = false
      ..bufferOutput = false;
    if (token == null) {
      headers
        ..set(HttpHeaders.contentTypeHeader, _mimeType)
        ..set(
          'content-disposition',
          "inline; filename*=UTF-8''${Uri.encodeComponent(_name)}",
        );
      return (const [], const []);
    }
    final boundary = 'file${Random.secure().nextInt(1 << 32)}';
    headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer ${token.reveal()}')
      ..set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
    final name = _name.replaceAll(RegExp(r'[\x00-\x1f"\\]'), '_');
    return (
      utf8.encode(
        '--$boundary\r\n'
        'content-disposition: form-data; name="file"; filename="$name"\r\n'
        'content-type: $_mimeType\r\n\r\n',
      ),
      utf8.encode('\r\n--$boundary--\r\n'),
    );
  }

  Future<HttpClientResponse> _send(
    HttpClientRequest request,
    List<int> head,
    int length,
    List<int> tail,
  ) async {
    final response = request.done..ignore();
    final sending = request.addStream(_content(head, length, tail))..ignore();
    try {
      final early = await Future.any([response, sending.then((_) => null)]);
      if (early != null) return early;
    } on SocketException {
      // A host that refuses the file closes the connection before it has all of
      // it, and may have said why.
      return await response;
    }
    _waitAgain(_times.uploadAnswer);
    return await request.close();
  }

  Stream<List<int>> _content(
    List<int> head,
    int length,
    List<int> tail,
  ) async* {
    _waitAgain(_times.uploadSilence);
    yield head;
    var sent = 0;
    // It can have grown since we counted.
    await for (final part in _file.openRead(0, length)) {
      yield part;
      _waitAgain(_times.uploadSilence);
      _onProgress?.call(sent += part.length, length);
    }
    yield tail;
  }

  Future<String> _read(HttpClientResponse response) async {
    final failure = switch (response.statusCode) {
      >= 200 && < 300 => null,
      HttpStatus.requestEntityTooLarge => UploadFailure.tooLarge,
      HttpStatus.unsupportedMediaType => UploadFailure.wrongType,
      HttpStatus.requestTimeout ||
      HttpStatus.tooManyRequests ||
      >= HttpStatus.internalServerError => UploadFailure.unreachable,
      _ => UploadFailure.refused,
    };
    if (failure != null) throw UploadException(failure);
    return await _textOf(response) ??
        (throw const UploadException(UploadFailure.badAnswer));
  }

  UploadedFile _addressIn(HttpClientResponse response, String body) {
    final saved = switch (_host) {
      final TokenHost host => switch (_jsonIn(body)) {
        {'saved_url': final String saved} =>
          saved.startsWith('/') ? '${host._at(saved)}' : saved,
        _ => null,
      },
      OpenHost(:final _uri) => switch (response.headers['location']?.first) {
        null => null,
        final location => _resolve(_uri, location)?.address,
      },
    };
    final link = saved == null ? null : ChatLink.parse(saved);
    if (link is! WebLink || !_isSafe(link, _context)) {
      throw const UploadException(UploadFailure.badAnswer);
    }
    return (
      address: link.address,
      isOnHost: link.contactUri.origin == _host._uri.origin,
    );
  }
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

/// Asks what [host] takes. Only some hosts say so, and the others tell when
/// they get the file.
Future<HostLimits> limitsOf(
  Gate gate,
  FileHost host,
  GateContext context,
) async {
  if (host is! TokenHost || !host._isAllowed(context)) return _unknownLimits;
  final client = gate._newClient(
    allowsPrivate: context._allowsPrivate(host._uri),
  );
  try {
    return await _askLimits(
      client,
      host,
    ).timeout(gate.times.firstByte, onTimeout: () => _unknownLimits);
  } on GateException {
    return _unknownLimits;
  } on IOException {
    return _unknownLimits;
  } finally {
    client.close(force: true);
  }
}

Future<HostLimits> _askLimits(HttpClient client, TokenHost host) async {
  final request = await client.getUrl(host._at('/upload/info'));
  request
    ..followRedirects = false
    ..headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0')
    ..headers.set(HttpHeaders.acceptHeader, 'application/json')
    ..headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
  final response = await request.close();
  final text = response.statusCode == HttpStatus.ok
      ? await _textOf(response)
      : null;
  final json = text == null ? null : _jsonIn(text);
  if (json is! Map<String, Object?>) return _unknownLimits;
  return (
    mostBytes: switch (json['max_size']) {
      final int most when most > 0 => most,
      _ => null,
    },
    endings: {
      if (json['allowed_extensions'] case final List<Object?> endings)
        for (final ending in endings.whereType<String>())
          ending.toLowerCase().replaceFirst('.', ''),
    },
  );
}
