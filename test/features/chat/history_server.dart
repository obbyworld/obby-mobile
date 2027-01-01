import 'dart:math';

import '../../engine/scripted_server.dart';

typedef SaidLine = ({String id, DateTime time, String nick, String text});

/// Keeps what was said in #tea and hands it out page by page.
final class HistoryServer {
  static const offers =
      'draft/chathistory batch server-time message-tags labeled-response '
      'echo-message';

  static final DateTime _start = DateTime.utc(2026, 3, 2, 9);

  /// What it still has, oldest first.
  final List<SaidLine> said = [];

  /// The requests it got, without tags.
  final List<String> asked = [];
  bool isSilent = false;
  bool refuses = false;

  /// It sends no more at a time, whatever the client asks for.
  int atMost = 1000;

  int _batches = 0;

  void add(int count, {String nick = 'bob'}) {
    for (var i = 0; i < count; i++) {
      final number = said.length + 1;
      said.add((
        id: 'm$number',
        time: DateTime.parse(timeOf(number)),
        nick: nick,
        text: 'line $number',
      ));
    }
  }

  bool answer(ScriptedClient client, String line) {
    final (tags, words) = switch (line.split(' ')) {
      [final tags, ...final words] when tags.startsWith('@') => (
        '$tags ',
        words,
      ),
      final words => ('', words),
    };
    switch (words) {
      case ['CHATHISTORY', final how, final chat, final point, ..., final most]:
        asked.add('$how $point');
        if (isSilent) return true;
        if (refuses || chat != '#tea') {
          client.say(
            '$tags:irc.test FAIL CHATHISTORY MESSAGE_ERROR $how $chat :No',
          );
          return true;
        }
        final page = _page(how, point, min(int.parse(most), atMost));
        final batch = 'b${_batches++}';
        client.say('$tags:irc.test BATCH +$batch chathistory $chat');
        for (final line in page) {
          client.say('@batch=$batch;${lineOf(line)}');
        }
        client.say(':irc.test BATCH -$batch');
        return true;
      case ['CHATHISTORY', ...]:
        return true;
      case ['PRIVMSG', final chat, ...final text]:
        client.say('$tags:${client.nick}!u@h PRIVMSG $chat ${text.join(' ')}');
        return true;
    }
    return false;
  }

  static String timeOf(int number) =>
      _start.add(Duration(minutes: number)).toIso8601String();

  static String lineOf(SaidLine line) =>
      'time=${line.time.toIso8601String()};msgid=${line.id} '
      ':${line.nick}!u@h PRIVMSG #tea :${line.text}';

  /// Says one more line to everybody who is here.
  void saySomething(ScriptedClient client) {
    add(1);
    client.say('@${lineOf(said.last)}');
  }

  List<SaidLine> _page(String how, String point, int most) {
    final [name, ...rest] = point.split('=');
    final at = switch (name) {
      '*' => said.length,
      'msgid' => said.indexWhere((line) => line.id == rest.single),
      _ => said.indexWhere(
        (line) => !line.time.isBefore(DateTime.parse(rest.single)),
      ),
    };
    final place = at < 0 ? said.length : at;
    final (from, to) = switch (how) {
      'LATEST' => (said.length - most, said.length),
      'BEFORE' => (place - most, place),
      'AFTER' => (place + 1, place + 1 + most),
      'AROUND' => (place - most ~/ 2, place + most ~/ 2),
      _ => (0, 0),
    };
    return said.sublist(from.clamp(0, said.length), to.clamp(0, said.length));
  }
}
