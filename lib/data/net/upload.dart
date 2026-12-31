part of 'gate.dart';

const HostLimits unknownLimits = (mostBytes: null, endings: {});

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
      TokenHost(:final _token) =>
        await _token() ??
            (throw const UploadException(UploadFailure.unreachable)),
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
    _tellNothing(request);
    request.bufferOutput = false;
    final headers = request.headers;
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
    _authorize(request, token);
    headers.set(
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
      HttpStatus.badGateway ||
      HttpStatus.serviceUnavailable ||
      HttpStatus.gatewayTimeout => UploadFailure.unreachable,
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

/// Asks what [host] takes. Only some hosts say so, and the others tell when
/// they get the file.
Future<HostLimits> limitsOf(
  Gate gate,
  FileHost host,
  GateContext context,
) async {
  if (host is! TokenHost || !host._isAllowed(context)) return unknownLimits;
  final client = gate._newClient(
    allowsPrivate: context._allowsPrivate(host._uri),
  );
  final Object? json;
  try {
    json = await _infoOf(
      client,
      host,
    ).timeout(gate.times.firstByte, onTimeout: () => null);
  } on GateException {
    return unknownLimits;
  } on IOException {
    return unknownLimits;
  } finally {
    client.close(force: true);
  }
  if (json is! Map<String, Object?>) return unknownLimits;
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

Future<Object?> _infoOf(HttpClient client, TokenHost host) async {
  final request = await client.getUrl(host._at('/upload/info'));
  _tellNothing(request);
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok) return null;
  return _jsonIn(await _textOf(response) ?? '');
}
