import 'package:obby_client/types.dart';

extension UsableCommands on Bot {
  static final _name = RegExp(r'^[^\s\p{C}@]+$', unicode: true);

  /// Leaves out a command whose name is more than one word. Who sends it would
  /// say or do what the bot wrote there.
  List<BotCommand> get usableCommands => [
    for (final command in commands)
      if (_name.hasMatch(command.name)) command,
  ];
}
