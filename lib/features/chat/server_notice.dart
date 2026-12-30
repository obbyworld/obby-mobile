import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';

enum NoticeKind {
  said,

  /// The server refused something.
  problem,

  /// The start of the message of the day, which every connection brings again.
  welcome,

  /// One more line of it.
  welcomeLine;

  bool get isWelcome => this == welcome || this == welcomeLine;
}

/// Something the server said to us alone.
@immutable
final class ServerNotice {
  const new({
    required this.id,
    required this.time,
    required this.text,
    this.kind = .said,
  });

  static const mostCharacters = 20000;

  /// Counts up.
  final int id;
  final DateTime time;
  final String text;
  final NoticeKind kind;

  ServerNotice withLine(String line) => ServerNotice(
    id: id,
    time: time,
    text: text.length < mostCharacters ? '$text\n$line' : text,
    kind: kind,
  );
}

typedef NoticeText = ({NoticeKind kind, String text});

final _refusal = RegExp(r'^[45]\d\d$');
final _welcomeMark = RegExp('^- ?');
const _noMessageOfTheDay = '422';

/// What of [event] is for the notices, or null.
NoticeText? noticeOf(ObbyEvent event) {
  switch (event) {
    case ObbyEventServerReply(:final severity, :final text):
      return (kind: severity == .fail ? .problem : .said, text: text);
    case ObbyEventRawLine(message: RawMessage(:final command, :final params))
        when params.isNotEmpty:
      final text = params.last;
      return switch (command.toUpperCase()) {
        'NOTICE' || 'PRIVMSG' || 'WALLOPS' => (kind: .said, text: text),
        'ERROR' => (kind: .problem, text: text),
        '375' => (kind: .welcome, text: text.replaceFirst(_welcomeMark, '')),
        '372' => (
          kind: .welcomeLine,
          text: text.replaceFirst(_welcomeMark, ''),
        ),
        _noMessageOfTheDay => null,
        // The first word is our nick, and those after it say what was refused.
        final number when _refusal.hasMatch(number) => (
          kind: .problem,
          text: params.length > 2
              ? '${params.sublist(1, params.length - 1).join(' ')}: $text'
              : text,
        ),
        _ => null,
      };
    default:
      return null;
  }
}
