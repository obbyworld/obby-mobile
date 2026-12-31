import 'dart:convert';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/slashes.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/styled_text.dart';

/// What a command still needs.
enum Missing { channel, nick, text }

/// A line that starts with `/`, which never goes to the chat as it is.
final class TypedCommand {
  const new _(this.name, this.rest);

  final String name;

  /// What follows the name.
  final String rest;

  /// The ones we run ourselves.
  static const names = {
    'me',
    'msg',
    'whisper',
    'join',
    'part',
    'nick',
    'whois',
    'away',
    'back',
    'raw',
    'quote',
  };

  static final _line = RegExp(
    '^(?:\\s|$formatCode)*/(\\S*)\\s*(.*)\$',
    dotAll: true,
  );
  static final _start = RegExp(r'\s*/(?!/)\S*');
  static final _space = RegExp(r'\s+');
  static final _firstWord = RegExp(r'^\S*\s*');
  static final _breaks = RegExp(r'[\r\n]+');

  /// Null when [text] is a message.
  static TypedCommand? read(String text) => switch (_line.firstMatch(text)) {
    final match? when isCommand(text) => TypedCommand._(
      withoutCodes(match[1]!).toLowerCase(),
      match[2]!.trimRight(),
    ),
    _ => null,
  };

  /// Where the name of the command ends, or 0 when [text] is a message.
  static int endOfName(String text) => _start.matchAsPrefix(text)?.end ?? 0;

  /// What the engine has to do, or what is [Missing]. [say] says a text in the
  /// open [chat]. What goes to somebody for whom it [showsEncrypted] never
  /// leaves as plain text.
  ({List<Command> commands, Missing? missing}) resolve({
    required String chat,
    required bool Function(String name) isChannel,
    required bool Function(String nick) showsEncrypted,
    required CommandSend Function(String text, SendKind kind) say,
  }) {
    final plain = withoutCodes(rest);
    final words = plain.split(_space);
    final first = words.first;
    final others = rest.replaceFirst(_firstWord, '');
    final encryptedOnly = _namesIn(first).any(showsEncrypted) ? true : null;
    return switch (name) {
      'me' when rest.isEmpty => _needs(.text),
      'me' => _does(say(rest, .action)),
      'msg' || 'whisper' when first.isEmpty => _needs(.nick),
      'msg' || 'whisper' when others.isEmpty => _needs(.text),
      'msg' => _does(
        CommandSend(
          id: Session.newId(),
          target: first,
          text: others,
          encryptedOnly: encryptedOnly,
        ),
      ),
      'whisper' when isChannel(chat) => _does(
        CommandSend(
          id: Session.newId(),
          target: first,
          text: others,
          context: chat,
          encryptedOnly: encryptedOnly,
        ),
      ),
      'whisper' => _needs(.channel),
      'join' when first.isEmpty => _needs(.channel),
      'join' => _joins(first.split(','), words.elementAtOrNull(1)?.split(',')),
      'part' when isChannel(first) => _does(
        CommandPart(channel: first, reason: _oneLine(others)),
      ),
      'part' when isChannel(chat) => _does(
        CommandPart(channel: chat, reason: _oneLine(rest)),
      ),
      'part' => _needs(.channel),
      'nick' when first.isEmpty => _needs(.nick),
      'nick' => _does(CommandSetNick(nick: first)),
      'whois' when first.isEmpty => _needs(.nick),
      'whois' => _does(CommandWhois(nick: first)),
      'away' => _does(CommandSetAway(message: _oneLine(rest))),
      'back' => _does(const CommandSetAway()),
      'raw' || 'quote' when plain.isEmpty => _needs(.text),
      'raw' || 'quote' => _sendsRaw(plain),
      'oper' => _sendsRaw('$name $plain'),
      _ => _sendsRaw('$name $rest'),
    };
  }

  /// Who reads what [command] says, which this line became. What the reader
  /// writes to the server word by word is up to them.
  Iterable<String> readersOf(Command command) => _speaking.contains(name)
      ? _namesIn(rest.split(_space).first)
      : readersIn(command);

  static const _speaking = {'privmsg', 'notice', 'cprivmsg', 'cnotice'};

  static ({List<Command> commands, Missing? missing}) _does(Command command) =>
      (commands: [command], missing: null);

  static ({List<Command> commands, Missing? missing}) _sendsRaw(String line) =>
      _does(CommandSendRawLine(line: _oneLine(line)!));

  static ({List<Command> commands, Missing? missing}) _needs(Missing missing) =>
      (commands: const [], missing: missing);

  static ({List<Command> commands, Missing? missing}) _joins(
    List<String> channels,
    List<String>? keys,
  ) => (
    commands: [
      for (final (index, channel) in channels.indexed)
        if (channel.isNotEmpty)
          CommandJoin(channel: channel, key: keys?.elementAtOrNull(index)),
    ],
    missing: null,
  );

  bool get _isHarmless => switch ((name, rest.split(_space))) {
    ('me' || 'topic' || 'part' || 'away' || 'back' || 'whois', _) => true,
    ('join' || 'nick', final words) => words.length == 1,
    ('msg' || 'whisper', [final targets, ...]) =>
      !targets.split(',').any(isService),
    _ => false,
  };

  static String? _oneLine(String text) =>
      text.isEmpty ? null : text.replaceAll(_breaks, ' ').trim();
}

/// Who reads what [command] says.
Iterable<String> readersIn(Command command) => switch (command) {
  CommandSend(:final target) => _namesIn(target),
  // A private command, or one with a password, goes to the bot itself.
  CommandRunBotCommand(:final target, :final bot) => [
    ..._namesIn(target),
    ?bot,
  ],
  _ => const [],
};

/// A server takes several targets at once, and `nick!user@host` for a person.
Iterable<String> _namesIn(String targets) => targets
    .split(',')
    .map((it) => it.replaceFirst(_status, '').split(_address).first);

final _status = RegExp('^[@%]+');
final _address = RegExp('[!@%]');

final _service = RegExp(
  r'^(?:\*.*|q|x|global|.*serv)(?:@.*)?$',
  caseSensitive: false,
);

/// Whether it takes logins, as the engine counts it, so that we never offer
/// again what it was told.
bool isService(String nick) => _service.hasMatch(nick);

final _login = RegExp(
  r'^\s*[\\/]*(?:msg\s+\S*serv(?:@\S*)?\s|'
  r'(?:(?:me|(?:msg|whisper)\s+\S+)\s+)?[:\\/]*'
  '(?:oper|pass|password|identify|register|ghost|recover|regain|release|'
  r'setpass|sendpass|resetpass|login|auth|sasl|nickserv)\b)',
  caseSensitive: false,
  multiLine: true,
);

final _operatorLogin = RegExp(r'(?<![\w#&])oper\b', caseSensitive: false);

/// Whether it can hold the password of an operator. A slip in the line leaves
/// the password in it, so the word counts wherever it stands.
bool isOperatorLogin(Command command) => switch (command) {
  CommandSendRawLine(:final line) => _operatorLogin.hasMatch(
    withoutCodes(line),
  ),
  _ => false,
};

/// Whether a text can hold a password or the key of a channel, so that we never
/// save it or offer it again. Only few commands cannot.
bool canHoldSecret(String raw) {
  final text = withoutCodes(raw);
  return _login.hasMatch(text) ||
      LineSplitter.split(text)
          .map(TypedCommand.read)
          .nonNulls
          .any((command) => !command._isHarmless);
}
