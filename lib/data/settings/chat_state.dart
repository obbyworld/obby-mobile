import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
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

/// Which message a text answers, and who alone reads that answer. The message
/// has no msgid on some servers, and `readers` is null when everybody in the
/// chat reads it.
typedef Answered = ({String? msgid, String? readers, bool isWhisper});

/// What the reader wrote in a chat and has not sent.
@immutable
final class Draft {
  const new({
    this.text = '',
    this.later = '',
    this.answered,
    this.attachments = const [],
  });

  final String text;

  /// What joined the draft while [text] is a command, which must not take it
  /// along. A draft with a command never reaches the disk, and neither does
  /// this.
  final String later;
  final Answered? answered;

  /// What `Drafts.attach` returned for each file.
  final List<String> attachments;

  bool get isEmpty =>
      text.isEmpty && later.isEmpty && answered == null && attachments.isEmpty;

  /// Whether it holds more than whom it answers.
  bool get hasContent =>
      text.trim().isNotEmpty || later.isNotEmpty || attachments.isNotEmpty;

  /// The same draft after the person [from] changed their name to [to].
  Draft renamed(
    CaseFolded from,
    String to,
    CaseFolded Function(String name) fold,
  ) => switch (answered) {
    (:final msgid, :final readers?, :final isWhisper)
        when fold(readers) == from =>
      Draft(
        text: text,
        later: later,
        answered: (msgid: msgid, readers: to, isWhisper: isWhisper),
        attachments: attachments,
      ),
    _ => this,
  };

  static Draft? fromJson(Object? json) => switch (json) {
    {
      'text': final String text,
      'answered': final Object? answered,
      'attachments': final List<Object?> attachments,
    }
        when answered == null || _answeredOf(answered) != null =>
      Draft(
        text: text,
        answered: _answeredOf(answered),
        attachments: List.unmodifiable(attachments.whereType<String>()),
      ),
    _ => null,
  };

  static Answered? _answeredOf(Object? json) => switch (json) {
    {
      'msgid': final String? msgid,
      'readers': final String? readers,
      'is_whisper': final bool isWhisper,
    } =>
      (msgid: msgid, readers: readers, isWhisper: isWhisper),
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'text': text,
    'answered': switch (answered) {
      (:final msgid, :final readers, :final isWhisper) => {
        'msgid': msgid,
        'readers': readers,
        'is_whisper': isWhisper,
      },
      null => null,
    },
    'attachments': attachments,
  };
}
