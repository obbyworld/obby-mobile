import 'dart:convert';

/// Control, bidirectional, zero-width and blank characters that can make a
/// name or an address read as another one.
final _hidden = RegExp(
  r'[\u{0}-\u{1f}\u{7f}-\u{9f}\u{ad}\u{34f}\u{61c}\u{115f}\u{1160}\u{17b4}'
  r'\u{17b5}\u{180b}-\u{180f}\u{200b}-\u{200f}\u{2028}-\u{202e}'
  r'\u{2060}-\u{206f}\u{2800}\u{3164}\u{feff}\u{ffa0}\u{fff9}-\u{fffb}'
  r'\u{e0000}-\u{e0fff}]',
  unicode: true,
);

/// The joiners that people type: inside an emoji, and in Persian after a letter
/// that would otherwise connect to the next one, where the break is visible.
final _visibleJoiner = RegExp(
  r'(?<=[\p{Extended_Pictographic}\u{fe0f}\u{1f3fb}-\u{1f3ff}])\u{200d}'
  r'(?=\p{Extended_Pictographic})'
  r'|(?<=(?![\u{622}-\u{625}\u{627}\u{629}\u{62f}-\u{632}\u{648}\u{698}])'
  r'(?=\p{L})\p{Script=Arabic})\u{200c}(?=(?=\p{L})\p{Script=Arabic})',
  unicode: true,
);

/// [text] with every hidden character written out as `%E2%80%AE`.
String revealHidden(String text) => text.replaceAllMapped(
  _hidden,
  (match) => [
    for (final byte in utf8.encode(match[0]!))
      '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
  ].join(),
);

/// [text] without its hidden characters, for a nick, a title or a file name.
String removeHidden(String text) => _replaceHidden(text, '');

const _longestName = 160;

/// A [name] from the network as a list can show it: cut, and with a mark where
/// a character hides, so that it cannot pass for another name.
String shownName(String name) => _replaceHidden(
  String.fromCharCodes(name.runes.take(_longestName)),
  '\u{fffd}',
).trim();

/// The name a channel or a person gave itself in its [metadata].
String? displayNameIn(Map<String, String> metadata) =>
    switch (shownName(metadata['display-name'] ?? '')) {
      '' => null,
      final name => name,
    };

/// What we call the channel [name], which has this [metadata].
String channelTitle(String name, Map<String, String> metadata) =>
    displayNameIn(metadata) ??
    shownName(name.replaceFirst(RegExp(r'^[#^$](?=.)'), ''));

String _replaceHidden(String text, String mark) {
  final joiners = {
    for (final match in _visibleJoiner.allMatches(text)) match.start,
  };
  return text.replaceAllMapped(
    _hidden,
    (match) => joiners.contains(match.start) ? match[0]! : mark,
  );
}
