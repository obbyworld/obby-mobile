import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/db/history_model.dart';

/// Where the reader stopped in a chat.
@immutable
final class ScrollPosition {
  const new(this.place, this.alignment);

  /// The chat follows the newest message.
  static const newest = ScrollPosition(null, 0);

  final MessagePlace? place;

  /// Where the message sits in the viewport, from 0 to 1.
  final double alignment;

  static ScrollPosition? fromJson(Object? json) => switch (json) {
    {
      'time_ms': final int timeMs,
      'id': final int id,
      'alignment': final num alignment,
    } =>
      ScrollPosition((timeMs: timeMs, id: id), alignment.toDouble()),
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'time_ms': place?.timeMs,
    'id': place?.id,
    'alignment': alignment,
  };
}

/// What the reader wrote in a chat and has not sent.
@immutable
final class Draft {
  const new({this.text = '', this.replyTo, this.attachments = const []});

  final String text;

  /// The msgid of the message it answers.
  final String? replyTo;

  /// What `Drafts.attach` returned for each file.
  final List<String> attachments;

  bool get isEmpty => text.isEmpty && replyTo == null && attachments.isEmpty;

  static Draft? fromJson(Object? json) => switch (json) {
    {
      'text': final String text,
      'reply_to': final String? replyTo,
      'attachments': final List<Object?> attachments,
    } =>
      Draft(
        text: text,
        replyTo: replyTo,
        attachments: List.unmodifiable(attachments.whereType<String>()),
      ),
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'text': text,
    'reply_to': replyTo,
    'attachments': attachments,
  };
}
