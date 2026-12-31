import 'dart:io';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';

/// Writes batches of 50 messages until it is killed, or nothing without a file.
Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty) return;
  final store = await HistoryStore.open(File(arguments.single));
  stdout.writeln(pid);
  for (var batch = 0; ; batch++) {
    await store.write.apply([
      ChatWrites(
        (
          network: (
            address: 'irc.example.org:6697',
            login: 'ada',
            bouncerNetwork: '',
          ),
          target: '#general',
        ),
        messages: [
          for (var i = 0; i < 50; i++)
            ChatMessage(
              key: MessageKey(timeMs: batch * 50 + i, seq: i),
              msgid: '$batch-$i',
              sender: 'bob',
              kind: const MessageKindPrivmsg(),
              text: 'word $batch ${'x' * 500}',
              mentionsMe: false,
              ignored: false,
              tags: const {},
              historical: false,
              own: false,
              pushed: false,
              reactions: const {},
            ),
        ],
      ),
    ], applyEdit: (message, _) => message);
    stdout.writeln(batch);
  }
}
