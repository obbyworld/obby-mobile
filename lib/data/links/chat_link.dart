import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/links/host_name.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:obby_mobile/data/net/media_format.dart';

const _longestAddress = 4096;
const _mailFields = {'subject', 'body'};
const _passwordFields = {'password', 'pass', 'key'};

/// Said about a name in old links, as in `irc://host/tea,needkey`.
const _linkWords = {'ischannel', 'needkey', 'needpass'};
const _longestName = 64;
const _mostChannels = 10;
const Map<String, MediaKind> _kinds = {
  'png': MediaKind.image,
  'jpg': MediaKind.image,
  'jpeg': MediaKind.image,
  'gif': MediaKind.image,
  'webp': MediaKind.image,
  'avif': MediaKind.image,
  'heic': MediaKind.image,
  'heif': MediaKind.image,
  'mp3': MediaKind.audio,
  'm4a': MediaKind.audio,
  'aac': MediaKind.audio,
  'ogg': MediaKind.audio,
  'oga': MediaKind.audio,
  'opus': MediaKind.audio,
  'flac': MediaKind.audio,
  'wav': MediaKind.audio,
  'mp4': MediaKind.video,
  'm4v': MediaKind.video,
  'mov': MediaKind.video,
  'webm': MediaKind.video,
};

final _unsafeCharacter = RegExp(r'[\s\\\x00-\x1f\x7f-\x9f]');
final _channelName = RegExp(r'^[#&+!^$][^\s,:\x00-\x1f\x7f-\x9f]+$');
final _nickName = RegExp(r'^[^\s,!@*?:\x00-\x1f\x7f-\x9f]+$');
final _hostInText = RegExp(
  r'(?:(?<=://)|(?<![\p{L}\p{N}_/.%=&?#-]))'
  r'(?:[\p{L}\p{N}_-]+[.\u3002\uff0e])+[\p{L}\p{N}-]{2,}',
  unicode: true,
);

/// An address that came from someone else, parsed once.
///
/// [address] is the only form of it: what the reader sees in the confirmation
/// is what opens.
@immutable
sealed class ChatLink {
  const new _({required this.address, required this.host, required this.label});

  /// The link in [text], or null when it has to stay plain text.
  static ChatLink? parse(String text) {
    final trimmed = text.trim();
    if (trimmed.length > _longestAddress ||
        _unsafeCharacter.hasMatch(trimmed)) {
      return null;
    }
    final parsed = Uri.tryParse(trimmed);
    return switch (parsed?.scheme) {
      'https' || 'http' => _web(parsed!, trimmed),
      'irc' || 'ircs' => _server(parsed!, trimmed),
      'mailto' => _mail(parsed!),
      _ => null,
    };
  }

  static WebLink? _web(Uri uri, String text) {
    final host = asciiHost(uri.host);
    if (host == null || !_hasUsablePort(uri)) return null;
    final contact = uri.replace(host: host);
    return WebLink._(
      contactUri: contact,
      address: '$contact',
      host: contact.hasPort
          ? '${_inAddress(host)}:${contact.port}'
          : _inAddress(host),
      label: _compact(_withHost(text, host)),
    );
  }

  static ServerLink? _server(Uri uri, String text) {
    final host = asciiHost(uri.host);
    if (host == null || !_hasUsablePort(uri)) return null;
    final (:names, :fields) = _wishesIn(text);
    final nick = uri.userInfo.isEmpty
        ? fields['nick']
        : percentDecoded(uri.userInfo.split(':').first);
    return ServerLink._(
      address: '${uri.replace(host: host)}',
      host: host,
      label: revealHidden(_withHost(text, host)),
      port: uri.hasPort ? uri.port : (uri.isScheme('ircs') ? 6697 : 6667),
      isSecure: uri.isScheme('ircs'),
      nick: _isName(nick, _nickName) ? nick! : '',
      channels: {
        for (final name in names.split(',')) ?_channelIn(percentDecoded(name)),
      }.take(_mostChannels).toList(),
      hasPassword:
          uri.userInfo.contains(':') ||
          fields.keys.any(_passwordFields.contains),
    );
  }

  /// What a link has behind its host. A channel starts with the character that
  /// also starts a fragment, so we read it from the text itself.
  static ({String names, Map<String, String?> fields}) _wishesIn(String text) {
    final start = text.indexOf(RegExp('[/?#]'), text.indexOf('://') + 3);
    final wishes = start < 0 ? '' : text.substring(start);
    final names = wishes.split('?').first;
    final query = wishes.substring(min(wishes.length, names.length + 1));
    return (
      names: names.startsWith('/') ? names.substring(1) : names,
      fields: {
        for (final field in query.split('&'))
          if (field.split('=') case [final name, final value, ...])
            name: percentDecoded(value),
      },
    );
  }

  /// Most links leave the `#` out, since it has a meaning of its own there.
  static String? _channelIn(String? name) {
    if (name == null || name.isEmpty || _linkWords.contains(name)) return null;
    final channel = r'#&+!^$'.contains(name[0]) ? name : '#$name';
    return _isName(channel, _channelName) ? channel : null;
  }

  static bool _isName(String? text, RegExp allowed) =>
      text != null && text.length <= _longestName && allowed.hasMatch(text);

  static MailLink? _mail(Uri uri) {
    final recipient = percentDecoded(uri.path);
    if (recipient == null ||
        !recipient.contains('@') ||
        _unsafeCharacter.hasMatch(recipient) ||
        percentDecoded(uri.query) == null ||
        !uri.queryParameters.keys.every(_mailFields.contains)) {
      return null;
    }
    final shown = revealHidden(recipient);
    return MailLink._(address: '$uri', host: shown, label: shown);
  }

  /// The label of the link in [text], or null when it has to stay plain text.
  static String? labelOf(String text) => parse(text)?.label;

  final String address;

  /// Who is contacted, never shortened.
  final String host;

  /// The short form for the inside of a message.
  final String label;

  @override
  bool operator ==(Object other) =>
      other is ChatLink && other.address == address;

  @override
  int get hashCode => address.hashCode;
}

/// A link that leaves the app, after a confirmation.
sealed class ExternalLink extends ChatLink {
  const new _({
    required super.address,
    required super.host,
    required super.label,
  }) : super._();

  bool get hasLogin => false;
  bool get isPlaintext => false;
  bool get isLookalike => false;
}

final class WebLink extends ExternalLink {
  const new _({
    required this.contactUri,
    required super.address,
    required super.host,
    required super.label,
  }) : super._();

  final Uri contactUri;

  @override
  bool get hasLogin => contactUri.userInfo.isNotEmpty;

  @override
  bool get isPlaintext => contactUri.isScheme('http');

  @override
  bool get isLookalike =>
      contactUri.host.split('.').any((label) => label.startsWith('xn--'));

  /// The end of the path, which the sender picked.
  String get fileName {
    final name = contactUri.path.split('/').last;
    return percentDecoded(name) ?? name;
  }

  /// What the name says that this is, when we can show or play it. Only the
  /// content tells for sure.
  MediaKind? get namedKind {
    final name = fileName.toLowerCase();
    // Browsers record sound into the same files as video.
    return isVoiceMessage && name.endsWith('.webm')
        ? MediaKind.audio
        : _kinds[name.split('.').last];
  }

  /// Whether the file has the name that our recorders give to a voice message.
  bool get isVoiceMessage => isVoiceMessageName(fileName);
}

bool isVoiceMessageName(String name) =>
    name.toLowerCase().startsWith(voiceMessage);

final class MailLink extends ExternalLink {
  const new _({
    required super.address,
    required super.host,
    required super.label,
  }) : super._();
}

/// A link to an IRC server, which fills in the connection form.
final class ServerLink extends ChatLink {
  const new _({
    required super.address,
    required super.host,
    required super.label,
    required this.port,
    required this.isSecure,
    required this.nick,
    required this.channels,
    required this.hasPassword,
  }) : super._();

  /// The link that brings others to [channel], or null when none can.
  static ServerLink? to(
    String channel, {
    required String host,
    required int port,
    required bool isSecure,
  }) {
    final uri = Uri(
      scheme: isSecure ? 'ircs' : 'irc',
      host: asciiHost(host) ?? '',
      port: port,
      pathSegments: [channel],
    );
    return switch (ChatLink._server(uri, '$uri')) {
      final link? when link.channels.firstOrNull == channel => link,
      _ => null,
    };
  }

  final int port;
  final bool isSecure;

  /// Empty when the link names none that a server could take.
  final String nick;
  final List<String> channels;

  /// Whether we left a password out.
  final bool hasPassword;
}

/// The first host [text] names that is not the one of [link], if any.
String? claimedHost(String text, ExternalLink link) {
  final target = _withoutWww(link.host.split('@').last.split(':').first);
  return _hostInText
      .allMatches(removeHidden(text))
      .map((match) => asciiHost(match[0]!.replaceAll(RegExp('[。．]'), '.')))
      .nonNulls
      .where((claimed) => _withoutWww(claimed) != target)
      .firstOrNull;
}

bool _hasUsablePort(Uri uri) =>
    !uri.hasPort || (uri.port > 0 && uri.port < 65536);

String _inAddress(String host) => host.contains(':') ? '[$host]' : host;

String _withoutWww(String host) =>
    host.startsWith('www.') ? host.substring(4) : host;

/// [text] with its host in the form that is contacted.
String _withHost(String text, String host) {
  final start = text.indexOf('://') + 3;
  final end = switch (text.indexOf(RegExp('[/?#]'), start)) {
    -1 => text.length,
    final end => end,
  };
  final authority = text.substring(start, end);
  final login = authority.lastIndexOf('@') + 1;
  final port = RegExp(r':\d*$').firstMatch(authority)?[0] ?? '';
  return text.replaceRange(
    start,
    end,
    '${authority.substring(0, login)}${_inAddress(host)}$port',
  );
}

String _compact(String address) {
  final short = _withoutWww(address.substring(address.indexOf('://') + 3));
  return revealHidden(
    short.endsWith('/') ? short.substring(0, short.length - 1) : short,
  );
}
