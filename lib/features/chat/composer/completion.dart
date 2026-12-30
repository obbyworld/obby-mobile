import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/bot_call.dart';
import 'package:obby_mobile/features/chat/composer/styled_text.dart';
import 'package:obby_mobile/features/chat/composer/typed_command.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_search.dart';

/// What the word before the caret can become.
typedef Suggestion = ({String title, String detail, String inserted});

/// Completes `@` to a nick, `:` to an emoji, and channels and commands by their
/// own first character.
final class Completion extends ChangeNotifier {
  new(
    this._session,
    this._values,
    this._text, {
    required this.chat,
    required this._texts,
  }) {
    _text.addListener(_find);
    _session.state.addListener(_findCommands);
  }

  static const _most = 50;

  final Session _session;
  final ValueStore _values;
  TextEditingController _text;
  final L10n Function() _texts;

  /// The name of the open chat.
  String chat;

  /// The best one first.
  List<Suggestion> get suggestions => _suggestions;
  List<Suggestion> _suggestions = const [];
  bool get isOpen => _suggestions.isNotEmpty;

  /// The index of the one that a key accepts.
  int get chosen => _chosen;
  int _chosen = 0;

  /// What we complete.
  String get word => _word;
  String _word = '';

  /// Where a word starts that the reader wants no help with.
  int? _closedAt;

  /// Where a word starts that Tab made a nick, without `@`.
  int? _nickAt;

  /// It is read again after every change, so we listen only while we need it.
  ValueListenable<List<Member>>? _members;

  @override
  void dispose() {
    _text.removeListener(_find);
    _members?.removeListener(_find);
    _session.state.removeListener(_findCommands);
    super.dispose();
  }

  void follow(TextEditingController text) {
    _text.removeListener(_find);
    _text = text..addListener(_find);
  }

  /// The bot command that [name] stands for, without its slash.
  OfferedCommand? offered(String name) {
    final typed = name.toLowerCase();
    bool isNamed(OfferedCommand it) =>
        typed == it.typed.toLowerCase() ||
        typed == '${it.command.name}@${it.bot.nick}'.toLowerCase();
    return _offeredBy(_members?.value ?? const []).firstWhereOrNull(isNamed);
  }

  /// Until the [members] are known, every bot may be in the channel, and the
  /// engine refuses the command when it is not.
  List<OfferedCommand> _offeredBy(List<Member> members) {
    final ClientState(:bots, :commands) = _session.state.value;
    final isInChannel = _isChannel(chat);
    if (bots.isEmpty) return const [];
    final here = {
      if (isInChannel)
        for (final member in members) member.person.nick.toLowerCase()
      else
        chat.toLowerCase(),
    };
    return offeredBy(
      bots,
      isInChannel: isInChannel,
      isHere: (nick) => here.isEmpty || here.contains(nick.toLowerCase()),
      taken: [
        ...TypedCommand.names,
        for (final command in commands) command.toLowerCase(),
      ],
    );
  }

  void choose(int index) {
    _chosen = index % _suggestions.length;
    notifyListeners();
  }

  /// Offers whole texts for an empty field.
  void offer(List<String> texts) {
    _suggestions = [
      for (final text in texts)
        (
          title: '',
          detail: withoutCodes(text).replaceAll('\n', ' '),
          inserted: text,
        ),
    ];
    notifyListeners();
  }

  void close() {
    if (_word.isNotEmpty) _closedAt = _wordStart;
    _find();
  }

  /// Completes the word before the caret as a nick, or returns false when it is
  /// none.
  bool completeNick() {
    final start = _wordStart;
    if (start == null || start == _text.selection.end) return false;
    _nickAt = start;
    _closedAt = null;
    _find();
    if (_suggestions case [final only]) {
      accept(only);
      return true;
    }
    return isOpen || (_members?.value.isEmpty ?? false);
  }

  void accept(Suggestion suggestion) {
    final text = _text.text;
    final start = _wordStart!;
    if (text[start] == ':') {
      rememberEmoji(_values.of(Setting.recentEmojis), suggestion.inserted);
    }
    final before = '${text.substring(0, start)}${suggestion.inserted} ';
    final after = text.substring(_text.selection.end);
    _text.value = TextEditingValue(
      text: before + (after.startsWith(' ') ? after.substring(1) : after),
      selection: TextSelection.collapsed(offset: before.length),
    );
  }

  int? get _wordStart {
    final caret = _text.selection;
    if (!caret.isValid || !caret.isCollapsed) return null;
    final before = _text.text.substring(0, caret.end);
    return _emojiName.firstMatch(before)?.start ??
        before.lastIndexOf(RegExp(r'\s')) + 1;
  }

  /// A time such as `12:30` and an address have none.
  static final _emojiName = RegExp(
    r'(?<![\p{L}\p{N}_:]):[\p{L}+-][\p{L}\p{N}_+-]+$',
    unicode: true,
  );

  /// A bot tells its commands a moment after we met it.
  void _findCommands() {
    if (_word.startsWith('/')) _find();
  }

  void _find() {
    final start = _wordStart;
    if (start != _closedAt || _text.text.isEmpty) _closedAt = null;
    if (start != _nickAt) _nickAt = null;
    final word = start == null || start == _closedAt
        ? ''
        : _text.text.substring(start, _text.selection.end);
    if (word != _word) _chosen = 0;
    _word = word;

    final isNick = word.isNotEmpty && (word[0] == '@' || start == _nickAt);
    final isCommand =
        _text.text.startsWith('/') && _session.state.value.bots.isNotEmpty;
    _followMembers(isNeeded: (isNick || isCommand) && _isChannel(chat));
    var found = switch (word) {
      '' => const <Suggestion>[],
      _ when isNick => _nicks(
        word[0] == '@' ? word.substring(1) : word,
        isAddressed: start == 0,
      ),
      _ when _emojiName.hasMatch(word) => _emoji(word.substring(1)),
      _ when start == 0 && word[0] == '/' => _commands(word.substring(1)),
      _ when _isChannel(word) => _channels(word),
      _ => const <Suggestion>[],
    };
    // Enter has to run or send a name that is complete.
    if (found.any((it) => it.inserted == word)) found = const [];
    if (found.isEmpty && !isOpen) return;
    _suggestions = found;
    if (_chosen >= found.length) _chosen = 0;
    notifyListeners();
  }

  void _followMembers({required bool isNeeded}) {
    if (isNeeded == (_members != null)) return;
    _members?.removeListener(_find);
    _members = isNeeded ? _session.membersOf(chat) : null;
    _members?.addListener(_find);
  }

  bool _isChannel(String name) => _values
      .of(Setting.channelPrefixes, server: _session.server)
      .value
      .contains(name[0]);

  List<Suggestion> _nicks(String query, {required bool isAddressed}) {
    final me = _session.state.value.me.nick;
    final all = switch (_members?.value) {
      null => [(nick: chat, displayName: '')],
      final members =>
        members
            .where((member) => member.person.nick != me)
            .map(
              (member) => (
                nick: member.person.nick,
                displayName: _displayNameOf(member.person.metadata),
              ),
            ),
    };
    return _best(
      query,
      all,
      names: (it) => [it.nick, it.displayName],
      suggest: (it) => (
        title: shownName(it.nick),
        detail: shownName(it.displayName),
        inserted: isAddressed ? '${it.nick}:' : it.nick,
      ),
    );
  }

  List<Suggestion> _channels(String word) => _best(
    word,
    _session.targets.value.where((it) => it.isChannel),
    inside: word.substring(1),
    names: (it) => [it.name, _displayNameOf(it.channelMetadata)],
    suggest: (it) => (
      title: shownName(it.name),
      detail: shownName(_displayNameOf(it.channelMetadata)),
      inserted: it.name,
    ),
  );

  List<Suggestion> _emoji(String query) {
    final tone = _values.of(Setting.emojiTone).value;
    return [
      for (final emoji in findEmoji(query, limit: _most))
        (
          title: tinted(emoji, tone),
          detail: emoji.shortName,
          inserted: tinted(emoji, tone),
        ),
    ];
  }

  static String _displayNameOf(Map<String, String> metadata) =>
      metadata['display-name'] ?? '';

  List<Suggestion> _commands(String query) {
    final texts = _texts();
    final ClientState(:commands, :can) = _session.state.value;
    final own = {
      'me': texts.composerCommandMe,
      'msg': texts.composerCommandMsg,
      // A whisper names its channel in a tag, as a reply names its message.
      if (_isChannel(chat) && can.reply)
        'whisper': texts.composerCommandWhisper,
      'join': texts.composerCommandJoin,
      'part': texts.composerCommandPart,
      'nick': texts.composerCommandNick,
      'away': texts.composerCommandAway,
      'back': texts.composerCommandBack,
    };
    return _best(
      query,
      {
        ...own,
        for (final command in commands)
          if (!own.containsKey(command.toLowerCase()))
            command.toLowerCase(): texts.composerCommandOfServer,
        for (final (:typed, :command, bot: _) in _offeredBy(
          _members?.value ?? const [],
        ))
          typed: command.description ?? '',
      }.entries,
      names: (it) => [it.key],
      suggest: (it) => (
        title: shownName('/${it.key}'),
        detail: removeHidden(it.value),
        inserted: '/${it.key}',
      ),
    );
  }

  /// The ones whose first name starts with [query], then the ones with a word
  /// that starts with [inside].
  static List<Suggestion> _best<T>(
    String query,
    Iterable<T> all, {
    required List<String> Function(T one) names,
    required Suggestion Function(T one) suggest,
    String? inside,
  }) {
    final start = query.toLowerCase();
    final word = (inside ?? query).toLowerCase();
    final (first, second) = (<T>[], <T>[]);
    for (final one in all) {
      if (first.length == _most) break;
      final lower = [for (final name in names(one)) name.toLowerCase()];
      if (lower.first.startsWith(start)) {
        first.add(one);
      } else if (second.length < _most &&
          lower.any((name) => _hasWord(name, word))) {
        second.add(one);
      }
    }
    return [...first, ...second].take(_most).map(suggest).toList();
  }

  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static bool _hasWord(String name, String start) {
    for (var at = name.indexOf(start); at >= 0;) {
      if (at == 0 || !_letter.hasMatch(name[at - 1])) return true;
      at = name.indexOf(start, at + 1);
    }
    return false;
  }
}
