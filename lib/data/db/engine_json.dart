import 'package:drift/drift.dart';
import 'package:obby_client/types.dart';

final TypeConverter<ChatMessage, String> messageJson = TypeConverter.json2(
  fromJson: _messageOf,
  toJson: (message) => message.toJson(),
);

/// A message that this version cannot read shows as an empty one, so the rest
/// of its chat stays readable.
ChatMessage _messageOf(Object? json) {
  try {
    return ChatMessage.fromJson(json! as Map<String, dynamic>);
    // The engine's types answer JSON of another shape with an error.
    // ignore: avoid_catching_errors
  } on Error {
    return ChatMessage(
      key: MessageKey(
        timeMs: switch (json) {
          {'key': {'time_ms': final int timeMs}} => timeMs,
          _ => 0,
        },
        seq: 0,
      ),
      sender: '',
      kind: const MessageKindNotice(),
      text: '',
      mentionsMe: false,
      tags: const {},
      historical: true,
      own: false,
      reactions: const {},
    );
  }
}

final TypeConverter<MessageEdit, String> editJson = TypeConverter.json2(
  fromJson: (json) => MessageEdit.fromJson(json! as Map<String, dynamic>),
  toJson: (edit) => edit.toJson(),
);

final TypeConverter<Command, String> commandJson = TypeConverter.json2(
  fromJson: (json) => Command.fromJson(json! as Map<String, dynamic>),
  toJson: (command) => command.toJson(),
);
