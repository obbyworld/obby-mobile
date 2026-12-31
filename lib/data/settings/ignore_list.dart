import 'package:obby_client/types.dart';

/// Whom the reader ignores, by the names of one server.
final class IgnoreList {
  new(Iterable<String> patterns, {required this._fold})
    : _masks = [for (final pattern in patterns) _maskOf(_fold(pattern))],
      asksForHost = patterns.any((pattern) => !pattern.endsWith('@*'));

  /// Whether a nick alone is not enough to decide.
  final bool asksForHost;

  final List<RegExp> _masks;
  final String Function(String text) _fold;

  static RegExp _maskOf(String pattern) {
    final mask = RegExp.escape(pattern)
        .replaceAll(r'\*', '.*')
        .replaceAll(r'\?', '.');
    return RegExp('^$mask\$');
  }

  bool hides(String nick, {String? host}) {
    if (_masks.isEmpty) return false;
    final name = _fold('$nick!@${host ?? ''}');
    return _masks.any((mask) => mask.hasMatch(name));
  }

  bool hidesMessage(ChatMessage message) =>
      !message.own && hides(message.sender, host: message.host);
}

/// The entry of the ignore list for what the reader typed, or null when it
/// would never match. A nick alone stands for everybody who uses it.
///
/// Messages come without the username of their sender, so a pattern cannot ask
/// for one.
String? ignorePatternOf(String typed) {
  final pattern = typed.trim();
  if (_nick.hasMatch(pattern)) return '$pattern!*@*';
  return _mask.hasMatch(pattern) ? pattern : null;
}

final _nick = RegExp(r'^[^\s!@]+$');
final _mask = RegExp(r'^[^\s!@]+!\*@[^\s!@]+$');
