import 'scripted_server.dart';

final _message = RegExp(r'^(?:@(\S+) )?((?:PRIVMSG|TAGMSG) (\S+).*)$');

/// Hands every message on to the person it is for, and echoes it. A line that
/// it [loses] gets no answer.
Future<ScriptedServer> startRelay({
  int port = 0,
  bool Function(String line)? loses,
}) async {
  late final ScriptedServer server;
  var sent = 0;
  return server = await ScriptedServer.start(
    port: port,
    offers: 'message-tags echo-message',
    answer: (client, line) {
      if (loses?.call(line) ?? false) return true;
      final match = _message.firstMatch(line);
      if (match == null) return false;
      final tags = 'msgid=${sent++};${match[1] ?? ''}';
      final reader = server.clients
          .where((other) => other.nick == match[3])
          .lastOrNull;
      for (final other in {client, ?reader}) {
        other.say('@$tags :${client.nick}!u@h ${match[2]}');
      }
      return true;
    },
  );
}
