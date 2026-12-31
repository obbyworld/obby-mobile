import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';

final _space = RegExp(r'\s+');
final _filter = RegExp(
  r'^(from|in|mentions|has|before|after):(.*)$',
  caseSensitive: false,
);
final _date = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// What the reader looks for with [typed], or null before they ask anything. A
/// filter that makes no sense is searched as a word, but one that is empty or
/// names no chat is still being typed.
HistorySearch? searchOf(
  String typed, {
  required ChatKey? Function(String name) chatNamed,
  NetworkKey? network,
  ChatKey? chat,
}) {
  final words = <String>[];
  String? from;
  String? mentions;
  AboutMe? aboutMe;
  var hasLink = false;
  DateTime? after;
  DateTime? before;
  var named = chat;
  final typedWords = typed.split(_space).where((word) => !_noValue(word));
  if (typedWords.isEmpty) return null;
  for (final word in typedWords) {
    final match = _filter.firstMatch(word);
    final value = match?[2] ?? '';
    final nick = value.replaceFirst('@', '');
    switch (match?[1]!.toLowerCase()) {
      case 'from' when nick.isNotEmpty:
        from = nick;
      case 'in':
        named = chatNamed(value) ?? named;
      case 'mentions' when nick.toLowerCase() == 'me':
        aboutMe = .all;
      case 'mentions' when nick.isNotEmpty:
        mentions = nick;
      case 'has' when value.toLowerCase() == 'link':
        hasLink = true;
      case 'after' when _dayOf(value) != null:
        after = _dayOf(value);
      case 'before' when _dayOf(value) != null:
        before = _dayOf(value);
      default:
        words.add(word);
    }
  }
  return HistorySearch(
    text: words.join(' '),
    chat: named,
    network: named == null ? network : null,
    from: from,
    mentions: mentions,
    aboutMe: aboutMe,
    hasLink: hasLink,
    fromMs: after?.millisecondsSinceEpoch,
    beforeMs: before?.millisecondsSinceEpoch,
  );
}

bool _noValue(String word) =>
    word.isEmpty || _filter.firstMatch(word)?[2] == '';

DateTime? _dayOf(String text) {
  final match = _date.firstMatch(text);
  if (match == null) return null;
  final [year, month, day] = [
    for (final part in match.groups([1, 2, 3])) int.parse(part!),
  ];
  final date = DateTime(year, month, day);
  return date.month == month && date.day == day ? date : null;
}

/// Where the words of [search] start and end in [text].
Iterable<Match> matchesIn(String text, HistorySearch search) {
  final words = [
    for (final word in [...search.text.split(_space), ?search.mentions])
      if (word.isNotEmpty) RegExp.escape(word),
  ]..sort((a, b) => b.length - a.length);
  if (words.isEmpty) return const [];
  return RegExp(
    words.join('|'),
    unicode: true,
    caseSensitive: false,
  ).allMatches(text);
}
