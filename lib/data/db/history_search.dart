import 'package:meta/meta.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';

enum AboutMe { all, mentions, replies }

/// What to look for in the saved history. Every condition given has to match.
@immutable
final class HistorySearch {
  const new({
    this.text = '',
    this.scope = const EverywhereScope(),
    this.from,
    this.mentions,
    this.aboutMe,
    this.hasLink = false,
    this.hasFile = false,
    this.fromMs,
    this.beforeMs,
  });

  /// Every word has to be there, and the last one may be half typed.
  final String text;
  final SearchScope scope;
  final String? from;
  final String? mentions;
  final AboutMe? aboutMe;
  final bool hasLink;
  final bool hasFile;

  /// Finds messages from [fromMs] on.
  final int? fromMs;

  /// Finds messages older than [beforeMs].
  final int? beforeMs;
}

sealed class SearchScope {
  const new();
}

final class EverywhereScope extends SearchScope {
  const new();
}

final class NetworkScope extends SearchScope {
  const new(this.network);

  final NetworkKey network;
}

final class ChatScope extends SearchScope {
  const new(this.chat);

  final ChatKey chat;
}

/// Someone said this, as opposed to a join, a mode change and the like.
bool isSpoken(MessageKind kind) => switch (kind) {
  MessageKindPrivmsg() || MessageKindNotice() => true,
  MessageKindCtcp(:final command) => command == 'ACTION',
  MessageKindJoin() ||
  MessageKindPart() ||
  MessageKindQuit() ||
  MessageKindKick() ||
  MessageKindNick() ||
  MessageKindTopic() ||
  MessageKindMode() => false,
};

/// The words of a message as we index them, and its other searchable facts as
/// marks, so one index answers every filter.
({String words, String marks}) indexedTextOf(
  ChatMessage message, {
  required int chat,
  required int network,
  required bool repliesToMe,
}) {
  final ChatMessage(:text, :kind, :redacted) = message;
  if (!isSpoken(kind) || redacted != null) return (words: '', marks: '');
  return (
    words: _indexedWords(text),
    marks: [
      _chatMark(chat),
      _networkMark(network),
      _senderMark(message.sender),
      if (repliesToMe) _replyMark else if (message.mentionsMe) _mentionMark,
      if (_link.hasMatch(text)) _linkMark,
      if (_file.hasMatch(text)) _fileMark,
    ].join(' '),
  );
}

/// The condition for SQLite's full text index. It is empty when [search] only
/// limits the dates, and null when nothing can match.
String? indexConditionOf(HistorySearch search, {int? chat, int? network}) {
  final HistorySearch(:text, :from, mentions: nick) = search;
  final typed = _phrasesOf(text);
  final mentioned = _phrasesOf(nick ?? '');
  if (typed.isEmpty && text.trim().isNotEmpty) return null;
  if (mentioned.isEmpty && nick != null) return null;
  return [
    for (final phrase in [...typed.reversed.skip(1), ...mentioned])
      'words : $phrase',
    if (typed.isNotEmpty) 'words : ${typed.last} *',
    if (chat != null) 'marks : ${_chatMark(chat)}',
    if (network != null) 'marks : ${_networkMark(network)}',
    if (from != null) 'marks : ${_senderMark(from)}',
    ?switch (search.aboutMe) {
      AboutMe.all => 'marks : ($_mentionMark OR $_replyMark)',
      AboutMe.mentions => 'marks : $_mentionMark',
      AboutMe.replies => 'marks : $_replyMark',
      null => null,
    },
    if (search.hasLink) 'marks : $_linkMark',
    if (search.hasFile) 'marks : $_fileMark',
  ].map((condition) => '($condition)').join(' AND ');
}

const _mostWords = 24;
const _mentionMark = 'mention';
const _replyMark = 'reply';
const _linkMark = 'link';
const _fileMark = 'file';

String _chatMark(int chat) => 'c$chat';
String _networkMark(int network) => 'n$network';

/// A nick may hold characters that end a word, so we index its code units.
String _senderMark(String nick) => [
  'f',
  for (final unit in nick.toLowerCase().codeUnits)
    unit.toRadixString(16).padLeft(4, '0'),
].join();

/// Drops IRC formatting and sets Chinese and Japanese characters apart, since
/// SQLite would index a whole sentence without spaces as one word.
String _indexedWords(String text) => text
    .replaceAll(_formatting, '')
    .replaceAllMapped(_unspacedScript, (match) => ' ${match[0]} ');

/// Quoted phrases of letters and digits only, so nothing the reader types is
/// read as a search operator.
List<String> _phrasesOf(String text) => [
  for (final piece in text.split(_space).take(_mostWords))
    if (_word.allMatches(_indexedWords(piece)).map((word) => word[0]!).toList()
        case final words when words.isNotEmpty)
      '"${words.join(' ')}"',
];

final _space = RegExp(r'\s+');
final _word = RegExp(r'[\p{L}\p{N}\p{M}]+', unicode: true);
final _formatting = RegExp(
  '\x03(?:[0-9]{1,2}(?:,[0-9]{1,2})?)?'
  '|\x04(?:[0-9a-fA-F]{6}(?:,[0-9a-fA-F]{6})?)?'
  '|[\x02\x0f\x11\x16\x1d\x1e\x1f]',
);
final _unspacedScript = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]',
  unicode: true,
);
final _link = RegExp(r'https?://\S', caseSensitive: false);
final _file = RegExp(
  r'https?://[^\s/]+/[^\s?#]*\.(?!(?:html?|php|aspx?|jsp)\b)'
  r'[a-z0-9]{2,5}(?=[\s?#)\]>,]|$)',
  caseSensitive: false,
);
