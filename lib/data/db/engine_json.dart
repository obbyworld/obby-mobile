import 'package:drift/drift.dart';
import 'package:obby_client/types.dart';

// What this version cannot read takes nothing else along: such a message is
// null, an edit changes nothing, and a message we were sending is empty.

final TypeConverter<ChatMessage?, String> messageJson = TypeConverter.json2(
  fromJson: (json) => _read(json, ChatMessage.fromJson),
  toJson: (message) => message!.toJson(),
);

final TypeConverter<MessageEdit, String> editJson = TypeConverter.json2(
  fromJson: (json) =>
      _read(json, MessageEdit.fromJson) ??
      const MessageEditUnreact(by: '', emoji: ''),
  toJson: (edit) => edit.toJson(),
);

final TypeConverter<Command, String> commandJson = TypeConverter.json2(
  fromJson: (json) =>
      _read(json, Command.fromJson) ??
      const CommandSend(id: 0, target: '', text: ''),
  toJson: (command) => command.toJson(),
);

T? _read<T>(Object? json, T Function(Map<String, dynamic> json) fromJson) {
  try {
    return fromJson(json! as Map<String, dynamic>);
    // The engine's types answer JSON of another shape with an error.
    // ignore: avoid_catching_errors
  } on Error {
    return null;
  }
}
