import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:unicode_emojis/unicode_emojis.dart';

/// The newest emoji that every phone we run on can draw.
const _drawnEverywhere = 13.0;
const _mostRecent = 24;

/// Every emoji this phone can draw.
final List<Emoji> shownEmoji = () {
  final usual = _widthOf('😀');
  return [
    for (final emoji in UnicodeEmojis.allEmojis)
      if (double.parse(emoji.addedIn) <= _drawnEverywhere ||
          (_widthOf(emoji.emoji) / usual - 1).abs() < 0.05)
        emoji,
  ];
}();

/// All emoji are equally wide. A box for a missing one is narrower, and a
/// sequence the font does not know falls apart into several.
double _widthOf(String emoji) => TextPainter.computeWidth(
  text: TextSpan(text: emoji, style: const TextStyle(fontSize: 20)),
  textDirection: TextDirection.ltr,
);

final _wordEnd = RegExp('[ _-]+');

/// The names of each emoji, prepared on the first search.
final List<({Emoji emoji, List<String> names})> _named = [
  for (final emoji in shownEmoji)
    (
      emoji: emoji,
      names: [
        for (final name in {...emoji.shortNames, emoji.name}) _joined(name),
      ],
    ),
];

String _joined(String name) => name.toLowerCase().replaceAll(_wordEnd, '_');

/// The emoji whose name fits [query], the closest first.
///
/// An exact name wins, then the start of one, then the start of any word, then
/// a part of a word.
List<Emoji> findEmoji(String query, {int? limit}) {
  final wanted = _joined(query.trim());
  if (wanted.isEmpty) return const [];
  final tiers = [<Emoji>[], <Emoji>[], <Emoji>[], <Emoji>[]];
  for (final (:emoji, :names) in _named) {
    final tier = names.map((name) => _tierOf(name, wanted)).nonNulls.minOrNull;
    if (tier != null) tiers[tier].add(emoji);
  }
  final found = tiers.expand((tier) => tier);
  return (limit == null ? found : found.take(limit)).toList();
}

int? _tierOf(String name, String wanted) => switch (name.indexOf(wanted)) {
  < 0 => null,
  0 => name.length == wanted.length ? 0 : 1,
  _ => name.contains('_$wanted') ? 2 : 3,
};

/// [emoji] in a skin tone from 1 to 5, or as it is when it has none.
String tinted(Emoji emoji, int tone) {
  if (tone == 0) return emoji.emoji;
  final code = (0x1f3fa + tone).toRadixString(16).toUpperCase();
  for (final variation in emoji.skinVariations ?? const <Emoji>[]) {
    final tones = variation.unified
        .split('-')
        .where((part) => part.startsWith('1F3F') && part != '1F3F4');
    if (tones.isNotEmpty && tones.every((part) => part == code)) {
      return variation.emoji;
    }
  }
  return emoji.emoji;
}

/// Puts [emoji] at the front of the [recent] ones.
void rememberEmoji(ValueNotifier<List<String>> recent, String emoji) =>
    recent.value = [
      emoji,
      ...recent.value.where((other) => other != emoji),
    ].take(_mostRecent).toList();
