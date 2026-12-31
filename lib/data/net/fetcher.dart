part of 'gate.dart';

const _mostRedirects = 3;
const int _mostMediaBytes = 50 * _megabyte;
const int _mostGrantedBytes = 500 * _megabyte;
const _mostRememberedFailures = 500;

/// Browsers stop a recording long before this size.
const int _mostRecordedBytes = 20 * _megabyte;

/// How long a fetch may take at each step.
final class GateTimes {
  const new({
    this.connect = const Duration(seconds: 5),
    this.firstByte = const Duration(seconds: 10),
    this.silence = const Duration(seconds: 15),
    this.image = const Duration(seconds: 60),
    this.longMedia = const Duration(minutes: 10),
    this.uploadSilence = const Duration(seconds: 60),
    this.uploadAnswer = const Duration(minutes: 2),
    this.passingFailure = const Duration(seconds: 30),
    this.lastingFailure = const Duration(hours: 1),
  });

  final Duration connect;
  final Duration firstByte;
  final Duration silence;
  final Duration image;
  final Duration longMedia;

  /// A slow phone needs a while for each part.
  final Duration uploadSilence;

  /// The host may look at the whole file before it answers.
  final Duration uploadAnswer;

  /// How long we leave an address alone after it failed.
  final Duration passingFailure;
  final Duration lastingFailure;
}

/// Fetches what [decide] agreed to, and gives back a local file.
///
/// Each redirect is decided again, the host is looked up once and the checked
/// address is the one we connect to, and the content has to be what the use
/// asks for, whatever its name and headers say.
final class Gate {
  new({
    required Directory cacheDirectory,
    this.network = const GateNetwork(),
    this.times = const GateTimes(),
    int mostCachedBytes = 200 * _megabyte,
  }) : _cache = MediaCache(cacheDirectory, mostBytes: mostCachedBytes);

  final GateNetwork network;
  final GateTimes times;

  /// What all its pictures share while they are decoded.
  final room = DecodingRoom();

  final MediaCache _cache;
  final _slots = _Slots();
  final _running = <MediaKey, _Transfer>{};
  final _failures = <TrustedUrl, _RememberedFailure>{};

  /// The pictures in the memory that have to go with their chat.
  final _decoded = <ImageProvider, TrustedUrl>{};

  // Connections are kept per permission, so one that was opened to a private
  // address is never reused for a chat that may not reach it.
  late final HttpClient _publicClient = _newClient(allowsPrivate: false);
  late final HttpClient _privateClient = _newClient(allowsPrivate: true);

  HttpClient _newClient({required bool allowsPrivate}) => network.newClient(
    allowsPrivate: allowsPrivate,
    connectTimeout: times.connect,
  );

  /// The size of the picture at [url] when it is on this device.
  Size? sizeOf(TrustedUrl url) => _cache.sizeOf(url._key);

  /// Starts to load [url], or joins the load that already runs.
  Future<GatedFile> fetch(TrustedUrl url, {OnProgress? onProgress}) {
    final running = _running[url._key];
    if (running != null && running.url == url && !running.isStopped) {
      return running.join(onProgress);
    }
    final transfer = _Transfer(url);
    _running[url._key] = transfer;
    transfer.run((transfer) async {
      try {
        await running?.settled;
        final file = await _load(transfer);
        await transfer.goesOn;
        return file;
      } on GateException catch (failure) {
        _remember(url, failure);
        rethrow;
      } on IOException catch (error) {
        final failure = GateException(switch (error) {
          TlsException() => GateFailure.badCertificate,
          FileSystemException() => GateFailure.notSaved,
          _ => GateFailure.unreachable,
        });
        _remember(url, failure);
        throw failure;
      } finally {
        transfer.end();
        if (_running[url._key] == transfer) _running.remove(url._key);
      }
    });
    return transfer.join(onProgress);
  }

  /// Tells that a caller of [fetch] no longer waits. The load stops when
  /// nobody does. What the reader tapped has one request only, so that ends.
  void leave(TrustedUrl url) {
    final running = _running[url._key];
    if (running?.url == url && !url.isGranted) running!.leave();
  }

  /// The reader does not want [url] any more.
  void cancel(TrustedUrl url) {
    final running = _running[url._key];
    if (running?.url == url) running!.stop(GateFailure.cancelled);
  }

  /// The reader tapped [url] again.
  void askAgain(TrustedUrl url) => _failures.remove(url);

  /// Tells that the image cache gets [picture], which is what [url] shows.
  void onDecode(TrustedUrl url, ImageProvider picture) {
    if (url._context.chat != null) _decoded[picture] = url;
  }

  void _dropDecoded(bool Function(MediaKey key) isMeant) =>
      _decoded.removeWhere((picture, url) {
        if (!isMeant(url._key)) return false;
        PaintingBinding.instance.imageCache.evict(picture);
        return true;
      });

  /// Deletes what the last run could not. It would wait for the first load
  /// otherwise.
  Future<void> deleteLeftovers() async {
    try {
      await _cache.isReady;
    } on FileSystemException {
      // The first load says so.
    }
  }

  /// Deletes what [server] made us load.
  Future<void> forgetServer(String server) async {
    _dropDecoded((key) => key.server == server);
    await _stopAll((key) => key.server == server);
    _failures.removeWhere((url, _) => url._context.server == server);
    await _cache.forget(server);
  }

  /// Deletes what a chat [GateContext.untilClosed] made us load.
  Future<void> forgetChat(String server, String chat) async {
    bool isMeant(MediaKey key) => key.server == server && key.chat == chat;
    _dropDecoded(isMeant);
    await _stopAll(isMeant);
    await _cache.forget(server, chat: chat);
  }

  Future<void> _stopAll(bool Function(MediaKey key) isMeant) => Future.wait([
    for (final MapEntry(:key, value: transfer) in _running.entries)
      if (isMeant(key)) (transfer..stop(GateFailure.cancelled)).settled,
  ]);

  void close() {
    for (final transfer in _running.values) {
      transfer.stop(GateFailure.cancelled);
    }
    _publicClient.close(force: true);
    _privateClient.close(force: true);
  }

  Future<GatedFile> _load(_Transfer transfer) async {
    final TrustedUrl(:_use, :_key) = transfer.url;
    final cached = await _cache.find(_key);
    if (cached != null && !_use._accepts(cached.format)) {
      throw const GateException(GateFailure.wrongType);
    }
    if (cached != null && _use != MediaUse.emojiPack) {
      return _use == MediaUse.file ? cached : await _measured(cached, _key);
    }
    final loading = switch (transfer.url) {
      _InlineImage() => _unpack(_key),
      final _RemoteUrl url => _download(transfer, url),
    };
    // A pack gets new emoji, so our copy is only for when nothing else comes.
    return cached == null
        ? await loading
        : await loading.onError<Exception>((_, _) => cached);
  }

  /// A file that was only saved so far is a picture without a size.
  Future<GatedFile> _measured(GatedFile cached, MediaKey key) async {
    final GatedFile(:file, :format, size: known) = cached;
    if (known != null || format.kind != MediaKind.image) return cached;
    final size = await _sizeOf(file, format);
    if (size == null) return cached;
    final part = await file.rename((await _cache.newPart()).path);
    return await _cache.keep(part, key, format, size: size);
  }

  Future<GatedFile> _unpack(MediaKey key) async {
    const refused = GateException(GateFailure.wrongType);
    const mostText = MediaUse.emojiImage;
    if (key.address.length > mostText._mostBytes * 3) throw refused;
    final Uint8List bytes;
    try {
      bytes = UriData.parse(key.address).contentAsBytes();
    } on FormatException {
      throw refused;
    }
    final format = MediaFormat.detect(bytes);
    if (format == null ||
        !mostText._accepts(format) ||
        bytes.length > mostText._mostBytes ||
        !isWithinLimits(bytes, format)) {
      throw refused;
    }
    final part = await _cache.newPart();
    await part.writeAsBytes(bytes);
    return await _cache.keep(part, key, format);
  }

  Future<GatedFile> _download(_Transfer transfer, _RemoteUrl url) async {
    _throwRememberedFailure(url);
    if (url.isGranted) _remember(url, const GateException(GateFailure.notHere));
    await _slots.take(url.uri.host, transfer);
    try {
      transfer.finishWithin(times.image);
      return await _follow(transfer, url);
    } finally {
      _slots.release(url.uri.host);
    }
  }

  Future<GatedFile> _follow(_Transfer transfer, _RemoteUrl url) async {
    var hop = url;
    for (var redirects = 0; redirects <= _mostRedirects; redirects++) {
      final response = await _request(transfer, hop);
      final target = response.headers['location']?.first;
      final isRedirect = const {
        301,
        302,
        303,
        307,
        308,
      }.contains(response.statusCode);
      if (!isRedirect || target == null) {
        return await _receive(transfer, url, response);
      }
      _hangUp(response);
      hop = _nextHop(hop, target);
    }
    throw const GateException(GateFailure.refusedRedirect);
  }

  /// A redirect gets the same decision as an address in a message.
  _RemoteUrl _nextHop(_RemoteUrl from, String location) {
    final link = _resolve(from.uri, location);
    if (link is! WebLink ||
        (from.uri.isScheme('https') && link.isPlaintext) ||
        !_isSafe(link, from._context)) {
      throw const GateException(GateFailure.refusedRedirect);
    }
    if (from.isGranted && link.contactUri.origin == from.uri.origin) {
      return _RemoteUrl(
        link.contactUri,
        from._use,
        from._context,
        file: from.file,
        isGranted: true,
      );
    }
    return switch (decide(link, from._use, from._context, file: from.file)) {
      LoadIt(url: final _RemoteUrl next) => next,
      _ => throw GateException(
        GateFailure.refusedRedirect,
        movedTo: from.isGranted ? link : null,
      ),
    };
  }

  Future<HttpClientResponse> _request(
    _Transfer transfer,
    _RemoteUrl hop,
  ) async {
    await transfer.goesOn;
    final client = hop._context._allowsPrivate(hop.uri)
        ? _privateClient
        : _publicClient;
    final request = await transfer.wait(
      client.getUrl(hop.uri).then((request) {
        if (transfer.isStopped) request.abort();
        return request;
      }),
    );
    _tellNothing(request);
    try {
      return await transfer.wait(request.close(), limit: times.firstByte);
    } on GateException {
      request.abort();
      rethrow;
    }
  }

  /// The client counts a response that nobody reads as a busy connection, so
  /// we have to close the ones we refuse.
  void _hangUp(HttpClientResponse response) =>
      unawaited(response.listen(null).cancel());

  Future<GatedFile> _receive(
    _Transfer transfer,
    _RemoteUrl url,
    HttpClientResponse response,
  ) async {
    final encodings = response.headers[HttpHeaders.contentEncodingHeader] ?? [];
    final refused = switch (response.statusCode) {
      HttpStatus.ok when encodings.any((it) => it != 'identity') =>
        GateFailure.wrongType,
      HttpStatus.ok => null,
      HttpStatus.requestTimeout ||
      HttpStatus.tooManyRequests ||
      >= HttpStatus.internalServerError => GateFailure.unreachable,
      _ => GateFailure.noFile,
    };
    if (refused != null) {
      _hangUp(response);
      throw GateException(refused);
    }
    final content = StreamIterator(response);
    File? part;
    try {
      final head = await _readHead(transfer, content);
      final file = url.file;
      final seen = file == null ? _formatOf(url, response, head) : null;
      final mostBytes = seen == null
          ? mostEncryptedBytes + encryptionLength
          : _mostBytes(url, seen);
      final total = response.contentLength;
      if (total > mostBytes) {
        throw GateException(GateFailure.tooLarge, bytes: total);
      }
      if (const {null, MediaKind.audio, MediaKind.video}.contains(seen?.kind)) {
        transfer.finishWithin(times.longMedia);
      }
      part = await _cache.newPart();
      await _write(
        transfer,
        content,
        head,
        part,
        mostBytes: mostBytes,
        total: total < 0 ? null : total,
      );
      final format = seen ?? await _open(part, file!);
      final isAccepted = url._use._accepts(format);
      if (url._use == MediaUse.file || !isAccepted) {
        final kept = await _cache.keep(part, url._key, format);
        // The reader can still hand on what is not what its sender says.
        return isAccepted
            ? kept
            : throw const GateException(GateFailure.wrongType);
      }
      final size = await _sizeOf(part, format);
      final isMoved = format == MediaFormat.webm && await _moveSound(part);
      return await _cache.keep(
        part,
        url._key,
        isMoved ? _soundFormat : format,
        size: size,
      );
    } finally {
      unawaited(content.cancel());
      if (part != null && part.existsSync()) await part.delete();
    }
  }

  /// How large a picture is, for anything that shows it.
  Future<Size?> _sizeOf(File file, MediaFormat format) async {
    if (format.kind != MediaKind.image && format.kind != MediaKind.data) {
      return null;
    }
    final bytes = await file.readAsBytes();
    final isFine = isWithinLimits(bytes, format);
    const refused = GateException(GateFailure.tooLarge);
    return switch (format) {
      MediaFormat.json => isFine ? null : throw refused,
      // One that is too large to show can still be saved.
      _ when !isFine => claimedSizeOf(bytes) ?? (throw refused),
      // Android decodes these before it tells us their size.
      MediaFormat.avif || MediaFormat.heic => await room.run(
        format,
        null,
        () => pictureSizeOf(bytes),
      ),
      _ => await pictureSizeOf(bytes),
    };
  }

  static final MediaFormat _soundFormat = Platform.isIOS || Platform.isMacOS
      ? MediaFormat.caf
      : MediaFormat.ogg;

  /// Browsers record sound as WebM. Apple's players refuse that, and Android's
  /// cannot seek in it, so we move the sound to a file they can play.
  static Future<bool> _moveSound(File part) async {
    if (await part.length() > _mostRecordedBytes) return false;
    return await Isolate.run(() {
      installNetworkGuard();
      final sound = opusIn(part.readAsBytesSync());
      if (sound == null) return false;
      part.writeAsBytesSync(
        _soundFormat == MediaFormat.caf ? sound.toCaf() : sound.toOgg(),
      );
      return true;
    });
  }

  Future<bool> _next(_Transfer transfer, StreamIterator<List<int>> content) =>
      transfer.wait(content.moveNext(), limit: times.silence);

  Future<Uint8List> _readHead(
    _Transfer transfer,
    StreamIterator<List<int>> content,
  ) async {
    final head = BytesBuilder();
    while (head.length < MediaFormat.headLength &&
        await _next(transfer, content)) {
      head.add(content.current);
    }
    return head.takeBytes();
  }

  MediaFormat _formatOf(
    _RemoteUrl url,
    HttpClientResponse response,
    Uint8List head,
  ) {
    final format = MediaFormat.detect(head);
    final declared = response.headers.value(HttpHeaders.contentTypeHeader);
    if (format == null ||
        !format.fits(declared) ||
        !url._use._accepts(format)) {
      throw const GateException(GateFailure.wrongType);
    }
    return format;
  }

  /// Puts the file that [part] holds in its place, and tells what it is.
  static Future<MediaFormat> _open(File part, EncryptedFile file) async {
    final EncryptedFile(:key, :nonce) = file;
    final format = await Isolate.run(() {
      installNetworkGuard();
      final Uint8List bytes;
      try {
        bytes = ObbyClient.decryptFile(part.readAsBytesSync(), key, nonce);
        // The engine answers a file that somebody changed with an error.
        // ignore: avoid_catching_errors
      } on ArgumentError {
        throw const GateException(GateFailure.altered);
      }
      part.writeAsBytesSync(bytes);
      return MediaFormat.detect(
        Uint8List.sublistView(
          bytes,
          0,
          min(bytes.length, MediaFormat.headLength),
        ),
      );
    });
    return format == null || format.kind == MediaKind.data
        ? MediaFormat.other
        : format;
  }

  Future<void> _write(
    _Transfer transfer,
    StreamIterator<List<int>> content,
    Uint8List head,
    File part, {
    required int mostBytes,
    required int? total,
  }) async {
    final output = await part.open(mode: FileMode.writeOnly);
    try {
      var written = head.length;
      if (written > mostBytes) throw const GateException(GateFailure.tooLarge);
      await output.writeFrom(head);
      while (await _next(transfer, content)) {
        written += content.current.length;
        if (written > mostBytes) {
          throw const GateException(GateFailure.tooLarge);
        }
        await output.writeFrom(content.current);
        transfer.tell(written, total);
      }
    } finally {
      await output.close();
    }
  }

  int _mostBytes(_RemoteUrl url, MediaFormat format) => switch (format.kind) {
    MediaKind.image || MediaKind.data => url._use._mostBytes,
    MediaKind.document => _mostMediaBytes,
    MediaKind.audio ||
    MediaKind.video => url.isGranted ? _mostGrantedBytes : _mostMediaBytes,
  };

  void _throwRememberedFailure(TrustedUrl url) {
    final remembered = _failures[url];
    if (remembered == null) return;
    if (url.isGranted || remembered.age.elapsed < remembered.lasts) {
      throw remembered.failure;
    }
    _failures.remove(url);
  }

  void _remember(TrustedUrl url, GateException failure) {
    if (failure.failure == GateFailure.cancelled) return;
    // A remembered failure that is thrown again keeps its age.
    if (identical(_failures[url]?.failure, failure)) return;
    if (_failures.length >= _mostRememberedFailures) {
      // Those the reader tapped are few, and may never be asked for again.
      final oldest = _failures.keys.firstWhereOrNull((it) => !it.isGranted);
      _failures.remove(oldest);
    }
    _failures[url] = (
      failure: failure,
      age: Stopwatch()..start(),
      lasts: failure.failure.isPassing
          ? times.passingFailure
          : times.lastingFailure,
    );
  }
}

typedef _RememberedFailure = ({
  GateException failure,
  Stopwatch age,
  Duration lasts,
});

void _tellNothing(HttpClientRequest request) => request
  ..followRedirects = false
  ..headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0')
  ..headers.set(HttpHeaders.acceptHeader, '*/*')
  ..headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
