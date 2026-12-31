part of 'gate.dart';

/// How much the reader lets load by itself.
enum MediaLevel {
  off,

  /// Files on the server's own file host.
  safe,

  /// Also the well-known media providers.
  trustedSources,
  external;

  bool operator >=(MediaLevel other) => index >= other.index;
}

const int _kilobyte = 1024;
const int _megabyte = 1024 * _kilobyte;

/// What an address is wanted for. The same address can be fine as a picture in
/// a message and refused as an emoji.
enum MediaUse {
  /// A picture in a message.
  picture(20 * _megabyte, trustsProviders: true),

  /// Media in a message, provider thumbnails and map tiles.
  media(20 * _megabyte, trustsProviders: true),

  /// Avatars, banners, member and server icons.
  avatar(2 * _megabyte, trustsProviders: true),
  thumbnail(20 * _megabyte),
  previewImage(5 * _megabyte),
  emojiPack(_megabyte),
  emojiImage(512 * _kilobyte),

  /// A file that the reader hands to another app. We never look into it.
  file(20 * _megabyte),

  /// The public list of servers.
  serverList(512 * _kilobyte);

  new(this._mostBytes, {this.trustsProviders = false});

  final int _mostBytes;
  final bool trustsProviders;

  bool _accepts(MediaFormat format) => switch (this) {
    file => true,
    media => format.kind != MediaKind.data,
    picture ||
    avatar ||
    thumbnail ||
    previewImage ||
    emojiImage => format.kind == MediaKind.image,
    emojiPack || serverList => format.kind == MediaKind.data,
  };
}

/// The server a piece of content came from, and what the reader allows there.
@immutable
final class GateContext {
  new({
    required this.server,
    required this.level,
    Iterable<String> trustedOrigins = const [],
    String? typedHost,
    this.allowsLoopback = !kReleaseMode,
  }) : chat = null,
       typedHost = typedHost == null ? null : asciiHost(typedHost),
       _trustedOrigins = {
         for (final origin in trustedOrigins)
           if (ChatLink.parse(origin)
               case WebLink(hasLogin: false) && final link)
             link.contactUri.origin,
       };

  new _in(this.chat, GateContext around)
    : server = around.server,
      level = around.level,
      typedHost = around.typedHost,
      allowsLoopback = around.allowsLoopback,
      _trustedOrigins = around._trustedOrigins;

  /// The same rules for a [chat] that may leave nothing behind. What it loads
  /// is gone after [Gate.forgetChat], and after the next start.
  GateContext untilClosed(String chat) => GateContext._in(chat, this);

  /// Keeps what one server made us load out of the reach of another one.
  final String server;

  /// Set for a chat that may leave nothing behind.
  final String? chat;
  final MediaLevel level;

  /// The host the reader entered for this server. It may be on their own
  /// network.
  final String? typedHost;

  /// Lets a development server run on this device, over plain http.
  final bool allowsLoopback;

  final Set<String> _trustedOrigins;

  bool _trusts(Uri uri) => _trustedOrigins.contains(uri.origin);

  bool _isDevelopmentHost(Uri uri) =>
      allowsLoopback &&
      _trusts(uri) &&
      (uri.host == 'localhost' ||
          (InternetAddress.tryParse(uri.host)?.isLoopback ?? false));

  bool _allowsPrivate(Uri uri) =>
      uri.host == typedHost || _isDevelopmentHost(uri);
}

/// What the bytes at an address have to go through before they are a file.
@immutable
final class Seal {
  const new(this.id, {required this.mostBytes, required this.open});

  /// Tells one seal from another.
  final String id;
  final int mostBytes;

  /// Returns the file, or null when the bytes are not what the sender sealed.
  /// It runs in an isolate of its own.
  final Uint8List? Function(Uint8List sealed) open;
}

/// An address the gate agreed to contact. Only [decide] and [allowOnce] make
/// one, and only a [Gate] can read what is inside.
@immutable
sealed class TrustedUrl {
  const new _(this._use, this._context);

  final MediaUse _use;
  final GateContext _context;

  String get _address;
  bool get isGranted;

  MediaKey get _key =>
      (server: _context.server, chat: _context.chat, address: _address);

  @override
  bool operator ==(Object other) =>
      other is TrustedUrl &&
      other._key == _key &&
      other._use == _use &&
      other._context.level == _context.level;

  @override
  int get hashCode => Object.hash(_key, _use, _context.level);

  @override
  String toString() => 'TrustedUrl(${_use.name})';
}

final class _RemoteUrl extends TrustedUrl {
  const new(
    this.uri,
    super._use,
    super._context, {
    this.seal,
    this.isGranted = false,
  }) : super._();

  final Uri uri;
  final Seal? seal;

  /// The reader tapped this one address, which counts for one request.
  @override
  final bool isGranted;

  @override
  String get _address => seal == null ? '$uri' : '$uri ${seal!.id}';
}

/// A picture that came inside an emoji pack.
final class _InlineImage extends TrustedUrl {
  const new(this._address, GateContext context)
    : super._(MediaUse.emojiImage, context);

  @override
  final String _address;

  @override
  bool get isGranted => false;
}

enum LinkReason {
  /// The media level is too low. The reader can still load it with a tap.
  level,

  /// Not https, a login in the address, an odd port, or a host that is a
  /// number or a private name.
  unsafeAddress,
}

sealed class GateDecision;

final class LoadIt extends GateDecision {
  new(this.url);

  final TrustedUrl url;
}

final class ShowLink extends GateDecision {
  new(this.reason);

  final LinkReason reason;
}

/// Whether [link] may load for [use], without touching the network.
GateDecision decide(
  ChatLink link,
  MediaUse use,
  GateContext context, {
  Seal? seal,
}) {
  if (link is! WebLink || !_isSafe(link, context)) {
    return ShowLink(LinkReason.unsafeAddress);
  }
  final uri = link.contactUri;
  return context.level >= _neededLevel(uri, use, context)
      ? LoadIt(_RemoteUrl(uri, use, context, seal: seal))
      : ShowLink(LinkReason.level);
}

MediaLevel _neededLevel(Uri uri, MediaUse use, GateContext context) {
  if (context._trusts(uri)) return MediaLevel.safe;
  return use.trustsProviders && _isAtAny(uri.host, _providers)
      ? MediaLevel.trustedSources
      : MediaLevel.external;
}

/// The reader tapped "load" on [link], which counts for this one address.
GateDecision allowOnce(
  ChatLink link,
  MediaUse use,
  GateContext context, {
  Seal? seal,
}) {
  if (link is! WebLink || !_isSafe(link, context)) {
    return ShowLink(LinkReason.unsafeAddress);
  }
  return LoadIt(
    _RemoteUrl(link.contactUri, use, context, seal: seal, isGranted: true),
  );
}

/// Decides about an image that [pack] names, by its full address, by a path
/// next to the pack, or as the picture itself.
GateDecision decideEmojiImage(
  String reference,
  TrustedUrl pack,
  GateContext context,
) {
  if (reference.startsWith('data:image/')) {
    return LoadIt(_InlineImage(reference, context));
  }
  final link = switch (pack) {
    _RemoteUrl(:final uri) => _resolve(uri, reference),
    _InlineImage() => null,
  };
  return link == null
      ? ShowLink(LinkReason.unsafeAddress)
      : decide(link, MediaUse.emojiImage, context);
}

ChatLink? _resolve(Uri base, String reference) {
  final relative = Uri.tryParse(reference);
  return relative == null
      ? null
      : ChatLink.parse('${base.resolveUri(relative)}');
}

bool _isSafe(WebLink link, GateContext context) {
  final uri = link.contactUri;
  if (link.hasLogin) return false;
  if (context._isDevelopmentHost(uri)) return true;
  if (link.isPlaintext) return false;
  if (uri.port != 443 && !context._trusts(uri)) return false;
  if (uri.host == context.typedHost) return true;
  return uri.host.contains('.') &&
      !isNumericHost(uri.host) &&
      !_isAtAny(uri.host, _privateNames);
}

bool _isAtAny(String host, Iterable<String> domains) =>
    domains.any((domain) => host == domain || host.endsWith('.$domain'));

const _privateNames = {
  'local', 'localhost', 'internal', 'onion', 'home.arpa', //
};

const _providers = {
  'youtube.com',
  'youtu.be',
  'vimeo.com',
  'soundcloud.com',
  'open.spotify.com',
  'media.tenor.com',
  'tenor.com',
  'media.giphy.com',
  'giphy.com',
  'imgur.com',
  'openstreetmap.org',
};
