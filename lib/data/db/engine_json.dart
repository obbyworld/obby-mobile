import 'package:drift/drift.dart';
import 'package:obby_client/types.dart';

final TypeConverter<ChatMessage, String> messageJson = TypeConverter.json2(
  fromJson: (json) => ChatMessage.fromJson(json! as Map<String, dynamic>),
  toJson: (message) => message.toJson(),
);

final TypeConverter<MessageEdit, String> editJson = TypeConverter.json2(
  fromJson: (json) => MessageEdit.fromJson(json! as Map<String, dynamic>),
  toJson: (edit) => edit.toJson(),
);

final TypeConverter<Command, String> commandJson = TypeConverter.json2(
  fromJson: (json) => Command.fromJson(json! as Map<String, dynamic>),
  toJson: (command) => command.toJson(),
);
