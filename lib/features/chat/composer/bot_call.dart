import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/usable_commands.dart';

/// A bot command as the reader types it.
typedef OfferedCommand = ({String typed, Bot bot, BotCommand command});

/// The commands of [bots] that run in a chat, when the bot [isHere].
///
/// Where several have one name, the engine runs the first bot, and a [taken]
/// name never reaches a bot. The others are typed with the name of their bot.
List<OfferedCommand> offeredBy(
  Iterable<Bot> bots, {
  required bool isInChannel,
  required bool Function(String nick) isHere,
  required Iterable<String> taken,
}) {
  final names = {...taken};
  return [
    for (final bot in bots)
      if (isHere(bot.nick))
        for (final command in bot.usableCommands)
          if (isInChannel ? command.public || command.private : command.pm)
            (
              typed: names.add(command.name.toLowerCase())
                  ? command.name
                  : '${command.name}@${bot.nick}',
              bot: bot,
              command: command,
            ),
  ];
}

/// A bot command whose options the reader fills in.
final class BotCall {
  /// Every word of [rest], or words in quotes, goes to its own option, and the
  /// last one takes what is left.
  new(this.offered, {String rest = ''}) {
    var left = rest.trim();
    for (final (index, option) in options.indexed) {
      if (index == options.length - 1) {
        textOf(option).text = left;
      } else {
        final match = _word.firstMatch(left)!;
        textOf(option).text =
            match[1]?.replaceAllMapped(_escaped, (it) => it[1]!) ?? match[2]!;
        left = left.substring(match.end);
      }
    }
  }

  static final _word = RegExp(
    r'^(?:"((?:[^"\\]|\\.)*)"(?!\S)|(\S*))\s*',
    dotAll: true,
  );
  static final _escaped = RegExp(r'\\(.)', dotAll: true);
  static final _special = RegExp(r'["\\]');
  static final _needsQuotes = RegExp(r'^$|^"|\s');

  final OfferedCommand offered;

  /// The ones the command needs come first.
  late final List<BotOption> options = [
    ...offered.command.options.where((option) => option.required),
    ...offered.command.options.where((option) => !option.required),
  ];
  late final Map<String, ({TextEditingController text, FocusNode focus})>
  fields = {
    for (final option in options)
      option.name: (text: TextEditingController(), focus: FocusNode()),
  };

  TextEditingController textOf(BotOption option) => fields[option.name]!.text;

  /// What the engine or we found wrong, by the name of the option.
  final Map<String, BotOptionProblem> problems = {};

  /// Whether only the bot sees it.
  bool isPrivate = false;

  /// Whether the reader decides who sees it. The engine keeps every command
  /// with a password private.
  bool get canBePrivate =>
      offered.command.public && offered.command.private && !takesPassword;

  bool get takesPassword => options.any((option) => option.kind == .password);

  /// The line that opens this again, without a password.
  String get line {
    final words = [
      for (final option in options)
        if (option.kind == .password) '' else textOf(option).text.trim(),
    ];
    final last = words.lastIndexWhere((it) => it.isNotEmpty);
    return [
      '/${offered.typed}',
      for (final (index, it) in words.take(last + 1).indexed)
        if (index < words.length - 1) _quoted(it) else it,
    ].join(' ');
  }

  static String _quoted(String words) {
    if (!_needsQuotes.hasMatch(words)) return words;
    final escaped = words.replaceAllMapped(_special, (it) => '\\${it[0]}');
    return '"$escaped"';
  }

  /// Finds what the command still needs. The engine checks the rest.
  void check() {
    problems.clear();
    for (final option in options) {
      if (option.required && textOf(option).text.trim().isEmpty) {
        problems[option.name] = .missing;
      }
    }
  }

  /// Starts at the first option that is wrong or empty.
  void focus() {
    if (options.isEmpty) return;
    final option = options.firstWhere(
      (option) => problems.isEmpty
          ? textOf(option).text.isEmpty
          : problems.containsKey(option.name),
      orElse: () => options.last,
    );
    fields[option.name]!.focus.requestFocus();
  }

  CommandRunBotCommand toCommand(String chat) => CommandRunBotCommand(
    target: chat,
    bot: offered.bot.nick,
    name: offered.command.name,
    private: isPrivate,
    options: {
      for (final MapEntry(:key, :value) in fields.entries)
        if (value.text.text.trim().isNotEmpty) key: value.text.text,
    },
  );

  void dispose() {
    for (final (:text, :focus) in fields.values) {
      text.dispose();
      focus.dispose();
    }
  }
}
