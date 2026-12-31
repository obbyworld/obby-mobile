import 'dart:convert';
import 'dart:typed_data';

enum MediaKind { image, audio, video, document, data }

/// The file types the app opens. Everything else is refused, above all the
/// ones that can name further addresses: SVG, HTML and playlists.
enum MediaFormat {
  png(MediaKind.image),
  jpeg(MediaKind.image),
  gif(MediaKind.image),
  webp(MediaKind.image),
  avif(MediaKind.image),
  heic(MediaKind.image),
  mp4(MediaKind.video),
  mov(MediaKind.video),
  webm(MediaKind.video),
  ogg(MediaKind.audio),

  /// We write these ourselves, and refuse one from a host.
  caf(MediaKind.audio),
  m4a(MediaKind.audio),
  mp3(MediaKind.audio),
  aac(MediaKind.audio),
  flac(MediaKind.audio),
  wav(MediaKind.audio),
  pdf(MediaKind.document),
  json(MediaKind.data),

  /// A file that we only hand on. We never find this one ourselves.
  other(MediaKind.document);

  new(this.kind);

  final MediaKind kind;

  String get mimeType => switch (this) {
    m4a => 'audio/mp4',
    mp3 => 'audio/mpeg',
    caf => 'audio/x-caf',
    mov => 'video/quicktime',
    pdf || json => 'application/$name',
    other => 'application/octet-stream',
    _ => '${kind.name}/$name',
  };

  /// How many first bytes [detect] needs.
  static const headLength = 512;

  /// The format of a file that starts with [head], whatever its name or its
  /// header says.
  static MediaFormat? detect(Uint8List head) {
    bool has(String signature, [int offset = 0]) =>
        head.length >= offset + signature.length &&
        latin1.decode(
              Uint8List.sublistView(head, offset, offset + signature.length),
            ) ==
            signature;

    if (has('\x89PNG\r\n\x1a\n')) return png;
    if (has('\xff\xd8\xff')) return jpeg;
    if (has('GIF87a') || has('GIF89a')) return gif;
    if (has('RIFF')) {
      if (has('WEBP', 8)) return webp;
      return has('WAVE', 8) ? wav : null;
    }
    if (has('ftyp', 4)) return _ofBrand(head);
    // Old cameras name no brand. No text starts with a size.
    if (head.length > 8 &&
        head[0] < 0x20 &&
        _movParts.any((it) => has(it, 4))) {
      return mov;
    }
    if (has('\x1a\x45\xdf\xa3')) return webm;
    if (has('OggS')) return ogg;
    if (has('fLaC')) return flac;
    if (has('ID3')) return mp3;
    if (has('%PDF-')) return pdf;
    if (head.length >= 2 && head[0] == 0xff) {
      if (head[1] & 0xf6 == 0xf0) return aac;
      if (head[1] & 0xe0 == 0xe0 && head[1] & 0x06 != 0) return mp3;
    }
    final start = head.indexWhere((byte) => byte > 0x20);
    return start >= 0 && (head[start] == 0x7b || head[start] == 0x5b)
        ? json
        : null;
  }

  static const _movParts = ['moov', 'mdat', 'wide', 'free', 'skip', 'pnot'];

  static MediaFormat? _ofBrand(Uint8List head) {
    if (head.length < 12) return null;
    return switch (latin1.decode(Uint8List.sublistView(head, 8, 12))) {
      'avif' || 'avis' => avif,
      'heic' || 'heix' || 'hevc' || 'hevx' || 'mif1' || 'msf1' => heic,
      'M4A ' || 'M4B ' => m4a,
      'qt  ' => mov,
      // The original photos of some cameras.
      'crx ' => null,
      _ => mp4,
    };
  }

  /// Whether a `Content-Type` of [declared] can be this format. Hosts that
  /// send no type, or only say "bytes", leave it to the content.
  bool fits(String? declared) {
    final type = declared?.split(';').first.trim().toLowerCase() ?? '';
    if (type.isEmpty ||
        type == 'application/octet-stream' ||
        type == 'binary/octet-stream') {
      return true;
    }
    return switch (kind) {
      MediaKind.image =>
        type.startsWith('image/') && !type.startsWith('image/svg'),
      MediaKind.audio || MediaKind.video =>
        (type.startsWith('audio/') ||
                type.startsWith('video/') ||
                type == 'application/ogg' ||
                type == 'application/mp4') &&
            !type.contains('mpegurl') &&
            !type.contains('scpls'),
      MediaKind.document => type == 'application/pdf',
      MediaKind.data =>
        type == 'application/json' ||
            type.endsWith('+json') ||
            type == 'text/plain',
    };
  }
}
