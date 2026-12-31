import 'dart:convert';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/styled_text.dart';

/// What a command still needs.
enum Missing { channel, nick, text }

/// A line that starts with `/`, which never goes to the chat as it is.
final class TypedCommand {
  const new _(this.name, this._rest);

  final String name;
  final String _rest;

  static final _line = RegExp(r'^\s*/(?!/)(\S*)\s*(.*)$', dotAll: true);
  static final _start = RegExp(r'\s*/(?!/)\S*');
  static final _space = RegExp(r'\s+');
  static final _breaks = RegExp(r'[\r\n]+');

  /// Null when [text] is a message. A comment, which starts with `//`, is one.
  static TypedCommand? read(String text) => switch (_line.firstMatch(text)) {
    final match? => TypedCommand._(
      match[1]!.toLowerCase(),
      match[2]!.trimRight(),
    ),
    null => null,
  };

  /// Where the name of the command ends, or 0 when [text] is a message.
  static int endOfName(String text) => _start.matchAsPrefix(text)?.end ?? 0;

  /// What the engine has to do, or what is [Missing]. [say] says a text in the
  /// open [chat].
  ({List<Command> commands, Missing? missing}) resolve({
    required String chat,
    required bool Function(String name) isChannel,
    required CommandSend Function(String text, SendKind kind) say,
  }) {
    final words = _rest.split(_space);
    final first = words.first;
    final others = _rest.substring(first.length).trimLeft();
    return switch (name) {
      'me' when _rest.isEmpty => _needs(.text),
      'me' => _does(say(_rest, .action)),
      'msg' || 'whisper' when first.isEmpty => _needs(.nick),
      'msg' || 'whisper' when others.isEmpty => _needs(.text),
      'msg' => _does(
        CommandSend(id: Session.newId(), target: first, text: others),
      ),
      'whisper' when isChannel(chat) => _does(
        CommandSend(
          id: Session.newId(),
          target: first,
          text: others,
          context: chat,
        ),
      ),
      'whisper' => _needs(.channel),
      'join' when first.isEmpty => _needs(.channel),
      'join' => _joins(first.split(','), words.elementAtOrNull(1)?.split(',')),
      'part' when isChannel(first) => _does(
        CommandPart(channel: first, reason: _oneLine(others)),
      ),
      'part' when isChannel(chat) => _does(
        CommandPart(channel: chat, reason: _oneLine(_rest)),
      ),
      'part' => _needs(.channel),
      'nick' when first.isEmpty => _needs(.nick),
      'nick' => _does(CommandSetNick(nick: first)),
      'away' => _does(CommandSetAway(message: _oneLine(_rest))),
      'back' => _does(const CommandSetAway()),
      'raw' || 'quote' when _rest.isEmpty => _needs(.text),
      'raw' || 'quote' => _does(CommandSendRawLine(line: _oneLine(_rest)!)),
      _ => _does(CommandSendRawLine(line: _oneLine('$name $_rest')!)),
    };
  }

  static ({List<Command> commands, Missing? missing}) _does(Command command) =>
      (commands: [command], missing: null);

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

  bool get _isHarmless => switch ((name, _rest.split(_space))) {
    ('me' || 'topic' || 'part' || 'away' || 'back', _) => true,
    ('join' || 'nick', final words) => words.length == 1,
    ('msg' || 'whisper', [final targets, ...]) =>
      !targets.split(',').any(isService),
    _ => false,
  };

  static String? _oneLine(String text) =>
      text.isEmpty ? null : text.replaceAll(_breaks, ' ').trim();
}

final _service = RegExp(
  r'^(?:\*.*|q|x|global|.*serv)(?:@.*)?$',
  caseSensitive: false,
);

/// Whether it takes logins, as the engine counts it, so that we never offer
/// again what it was told.
bool isService(String nick) => _service.hasMatch(nick);

final _login = RegExp(
  r'^\s*/?(?:msg\s+\S*serv(?:@\S*)?\s|(?:msg\s+\S+\s+)?'
  '(?:oper|pass|password|identify|register|ghost|recover|regain|release|'
  r'setpass|sendpass|resetpass|login|auth|sasl|nickserv)\b)',
  caseSensitive: false,
  multiLine: true,
);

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
