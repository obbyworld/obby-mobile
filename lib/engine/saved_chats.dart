import 'package:drift/isolate.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

/// The chats to give a new engine: our channels, and everyone we talked to.
///
/// A history we cannot read must not keep us offline, so then these are the
/// channels alone.
Future<List<SavedTarget>> savedChatsOf(
  SetUp server, {
  required HistoryStore disk,
  required HistoryStore memory,
}) async {
  try {
    return await _readChats(server, disk, memory);
  } on DriftRemoteException {
    return [
      for (final MapEntry(key: name, value: key) in server.channels.entries)
        SavedTarget(
          name: name,
          isChannel: true,
          key: key,
          readMarker: const ReadMarkerNotTold(),
          messages: const [],
        ),
    ];
  }
}

Future<List<SavedTarget>> _readChats(
  SetUp server,
  HistoryStore disk,
  HistoryStore memory,
) async {
  final summaries = {
    for (final history in [disk.read, memory.read])
      for (final summary in await history.summaries(server.network))
        summary.target: summary,
  };
  final channels = {
    for (final name in server.channels.keys)
      ObbyClient.fold(name, casemapping: server.casemapping): name,
  };
  final people = summaries.keys.where(
    (target) =>
        target.isNotEmpty && !server.channelPrefixes.contains(target[0]),
  );
  return [
    for (final target in [...channels.keys, ...people])
      await _savedChat(
        ChatTimeline(
          disk: disk,
          memory: memory,
          key: () => (network: server.network, target: target),
          casemapping: () => server.casemapping,
          changes: const Stream.empty(),
          ask: (_, _) => throw UnsupportedError('there is no connection yet'),
        ),
        target,
        channel: channels[target],
        key: server.channels[channels[target]],
        readMs: summaries[target]?.readMs,
      ),
  ];
}

Future<SavedTarget> _savedChat(
  ChatTimeline chat,
  CaseFolded target, {
  required String? channel,
  required String? key,
  required int? readMs,
}) async {
  final messages = [
    for (final row in (await chat.newest()).messages) row.message,
  ];
  // Only their own messages show how they spell their nick.
  final spelled = messages.where((message) => !message.own).lastOrNull?.sender;
  return SavedTarget(
    name: channel ?? spelled ?? target,
    isChannel: channel != null,
    key: key,
    readMarker: switch (readMs) {
      null => const ReadMarkerNotTold(),
      0 => const ReadMarkerNeverRead(),
      final timeMs => ReadMarkerAt(timeMs: timeMs),
    },
    messages: messages,
  );
}
