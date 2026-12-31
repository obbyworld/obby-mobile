import 'package:drift/isolate.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

typedef SavedChats = ({List<SavedTarget> chats, int? caughtUpMs});

/// The chats to give a new engine: our channels, and everyone we talked to.
///
/// A history we cannot read must not keep us offline, so then these are the
/// channels alone.
Future<SavedChats> savedChatsOf(
  SetUp server, {
  required HistoryStore disk,
  required HistoryStore memory,
}) async {
  try {
    return (
      chats: await _readChats(server, disk, memory),
      caughtUpMs: server.savedAt == server.network
          ? await disk.read.caughtUpMs(server.network)
          // Others can have written to this login long before.
          : 1,
    );
  } on DriftRemoteException {
    return (
      chats: [
        for (final MapEntry(key: name, value: key) in server.channels.entries)
          SavedTarget(
            name: name,
            isChannel: true,
            key: key,
            readMarker: const ReadMarkerNotTold(),
            messages: const [],
          ),
      ],
      caughtUpMs: null,
    );
  }
}

/// The chat with [nick] as it is saved, or an empty one.
Future<SavedTarget> savedChatWith(
  String nick, {
  required NetworkKey network,
  required String casemapping,
  required HistoryStore disk,
  required HistoryStore memory,
}) async {
  final target = ObbyClient.fold(nick, casemapping: casemapping);
  try {
    final summaries = await _summariesOf(network, disk, memory);
    return await _savedChat(
      ChatTimeline.saved(
        disk: disk,
        memory: memory,
        chat: (network: network, target: target),
        casemapping: casemapping,
      ),
      target,
      channel: null,
      nick: nick,
      key: null,
      readMs: summaries[target]?.readMs,
    );
  } on DriftRemoteException {
    return SavedTarget(
      name: nick,
      isChannel: false,
      readMarker: const ReadMarkerNotTold(),
      messages: const [],
    );
  }
}

Future<Map<String, ChatSummary>> _summariesOf(
  NetworkKey network,
  HistoryStore disk,
  HistoryStore memory,
) async => {
  for (final history in [disk.read, memory.read])
    for (final summary in await history.summaries(network))
      summary.target: summary,
};

Future<List<SavedTarget>> _readChats(
  SetUp server,
  HistoryStore disk,
  HistoryStore memory,
) async {
  final network = server.savedAt;
  final summaries = await _summariesOf(network, disk, memory);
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
        ChatTimeline.saved(
          disk: disk,
          memory: memory,
          chat: (network: network, target: target),
          casemapping: server.casemapping,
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
  String? nick,
}) async {
  final messages = [
    for (final row in (await chat.newest()).messages) row.message,
  ];
  // Only their own messages show how they spell their nick.
  final spelled = messages.where((message) => !message.own).lastOrNull?.sender;
  return SavedTarget(
    name: channel ?? spelled ?? nick ?? target,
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
