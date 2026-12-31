import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/db/history_writer.dart';

const NetworkKey network = (
  address: 'irc.example.org:6697',
  login: 'ada',
  bouncerNetwork: '',
);
const ChatKey general = (network: network, target: '#general');

/// Stands in for the engine, which keeps the text of a deleted message.
ChatMessage applyEdit(ChatMessage message, MessageEdit edit) => switch (edit) {
  MessageEditReact(:final by, :final emoji) => _changed(
    message,
    reactions: {
      ...message.reactions,
      emoji: [...?message.reactions[emoji], by],
    },
  ),
  MessageEditUnreact(:final by, :final emoji) => _changed(
    message,
    reactions: {
      ...message.reactions,
      emoji: [...?message.reactions[emoji]]..remove(by),
    },
  ),
  MessageEditPreview(:final preview) => _changed(message, preview: preview),
  MessageEditRedact(:final by, :final reason) => _changed(
    message,
    redacted: Redaction(by: by, reason: reason),
  ),
};

ChatMessage _changed(
  ChatMessage message, {
  Map<String, List<String>>? reactions,
  LinkPreview? preview,
  Redaction? redacted,
}) => ChatMessage(
  key: message.key,
  msgid: message.msgid,
  sender: message.sender,
  kind: message.kind,
  text: message.text,
  mentionsMe: message.mentionsMe,
  ignored: message.ignored,
  tags: message.tags,
  historical: message.historical,
  own: message.own,
  pushed: message.pushed,
  replyTo: message.replyTo,
  reactions: reactions ?? message.reactions,
  linkPreview: preview ?? message.linkPreview,
  redacted: redacted ?? message.redacted,
);

ChatMessage said(
  String text, {
  required int at,
  String? msgid,
  String by = 'bob',
  MessageKind kind = const MessageKindPrivmsg(),
  bool mentionsMe = false,
  bool ignored = false,
  bool own = false,
  bool historical = false,
  bool pushed = false,
  String? replyTo,
  Map<String, String> tags = const {},
  Redaction? redacted,
  MessageEncryption? encryption,
  String? account,
  String? context,
  String? recipient,
}) => ChatMessage(
  key: MessageKey(timeMs: at, seq: at),
  msgid: msgid,
  sender: by,
  kind: kind,
  text: text,
  mentionsMe: mentionsMe,
  ignored: ignored,
  tags: tags,
  historical: historical,
  own: own,
  pushed: pushed,
  replyTo: replyTo,
  reactions: const {},
  redacted: redacted,
  encryption: encryption,
  account: account,
  context: context,
  recipient: recipient,
);

ModelChangeMessageEdited edited(String msgid, MessageEdit edit) =>
    ModelChangeMessageEdited(target: '#general', msgid: msgid, edit: edit);

File newHistoryFile() {
  final folder = Directory.systemTemp.createTempSync('history');
  addTearDown(() => folder.deleteSync(recursive: true));
  return File('${folder.path}/history.db');
}

Future<HistoryStore> openHistory([File? file]) async {
  final store = await HistoryStore.open(file ?? newHistoryFile());
  addTearDown(store.closeForAll);
  return store;
}

extension HistoryHelpers on HistoryStore {
  Future<ChatChanges?> save(
    List<ChatMessage> messages, {
    List<Replacement> replacements = const [],
    ChatKey chat = general,
    bool isKept = true,
    List<int> ids = const [],
    List<ModelChangeMessageEdited> edits = const [],
    ServerPage? page,
    ({int fromMs, int toMs})? gap,
    List<int> confirmed = const [],
  }) async => (await write.apply([
    ChatWrites(
      chat,
      isKept: isKept,
      messages: messages,
      replacements: replacements,
      ids: ids,
      edits: edits,
      page: page,
      gap: gap,
      confirmed: confirmed,
    ),
  ], applyEdit: applyEdit)).firstOrNull;

  Future<List<String>> texts([ChatKey chat = general]) async =>
      (await read.window(chat)).texts;

  Future<int> count([ChatKey chat = general]) async {
    final days = await read.days(chat);
    return days.fold<int>(0, (sum, day) => sum + day.messages);
  }
}

extension WriteHelpers on HistoryWriter {
  Future<void> markRead(ChatKey chat, int timeMs, {bool isKept = true}) =>
      apply([
        ChatWrites(chat, isKept: isKept, readMs: timeMs),
      ], applyEdit: applyEdit);
}

extension WindowTexts on HistoryWindow {
  List<String> get texts => [for (final row in messages) row.message.text];
}

extension PageTexts on SearchPage {
  List<String> get texts => [for (final hit in hits) hit.message.message.text];
}
