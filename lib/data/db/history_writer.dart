import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/chat_merge.dart';
import 'package:obby_mobile/data/db/damaged_file.dart';
import 'package:obby_mobile/data/db/history_database.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';

/// Changes the saved history.
final class HistoryWriter {
  new(this._db, {required this._isInMemory});

  final HistoryDatabase _db;

  /// Nothing here reaches the disk, so every chat may be kept.
  final bool _isInMemory;

  /// Deleted text also sits in SQLite's journal until that is emptied, which
  /// has to wait for running reads.
  bool _isJournalStale = true;

  /// Saves what happened since the last call, all of it or nothing.
  Future<List<ChatChanges>> apply(
    List<ChatWrites> writes, {
    required ApplyEdit applyEdit,
  }) async {
    if (!writes.any(_mayChangeAnything)) return const [];
    final confirmed = [for (final chat in writes) ...chat.confirmed];
    final changes = await _db.transaction(() async {
      if (confirmed.isNotEmpty) await _db.removeSends(jsonEncode(confirmed));
      return [
        for (final chat in writes)
          if (_mayChangeAnything(chat)) ?await _applyTo(chat, applyEdit),
      ];
    });
    await _emptyJournal();
    return changes;
  }

  /// Moves the read position forward. It never moves back.
  Future<void> markRead(ChatKey chat, Keeping keeping, int timeMs) =>
      _db.transaction(() async {
        final row = _keeps(keeping)
            ? await _addChat(chat)
            : await _db.findChat(chat);
        if (row != null) await _db.markRead(timeMs, row.id);
      });

  /// Returns the id to send with, or null for a chat that may not be saved.
  Future<int?> addSend(
    ChatKey chat,
    Keeping keeping, {
    required int timeMs,
    required Command command,
  }) async {
    if (!_keeps(keeping)) return null;
    return await _db.transaction(() async {
      final row = await _addChat(chat);
      return await _db
          .into(_db.sends)
          .insert(
            SendsCompanion.insert(
              chat: row.id,
              timeMs: timeMs,
              command: command,
            ),
          );
    });
  }

  Future<void> failSend(int id, String failure) => _db.failSend(failure, id);

  /// Call once at the start of the app, when nothing can be on its way.
  Future<void> failUnfinishedSends(String failure) =>
      _db.failUnfinishedSends(failure);

  Future<void> removeSend(int id) => _db.removeSends(jsonEncode([id]));

  /// Lets a chat keep its history under a new name. When that name already has
  /// a history, both stay as they are.
  Future<void> renameChat(ChatKey chat, CaseFolded target) async {
    final row = await _db.findChat(chat);
    if (row != null) await _db.renameChat(target, row.id);
  }

  /// Deletes what was said in a chat and keeps its read position.
  Future<void> clearChat(ChatKey chat) async {
    final row = await _db.findChat(chat);
    if (row == null) return;
    await _clear(row.id);
    await _giveSpaceBack();
  }

  /// Forgets a server. Remove the server itself only after this is done, so an
  /// interrupted call can be repeated.
  Future<void> clearServer(NetworkKey network) async {
    final id = await _db.networkIdOf(network);
    if (id == null) return;
    for (final chat in await _db.chatIdsOf(id).get()) {
      await _clear(chat);
    }
    await _db.dropNetworkRow(id);
    await _giveSpaceBack();
  }

  Future<void> clearEverything() async {
    await _db.deleteMessages((_) => const Constant(true));
    await _db.delete(_db.networks).go();
    await _giveSpaceBack();
    final file = await _db.customSelect('PRAGMA database_list').get();
    damagedFilesOf(file.first.read('file')).forEach(_deleteIfThere);
  }

  /// Deletes the oldest messages of all chats until the history is within
  /// [mostBytes] and nothing is older than [oldestMs].
  Future<void> trim({int? mostBytes, int? oldestMs}) async {
    var deleted = 0;
    if (oldestMs != null) {
      deleted += await _dropBefore(oldestMs);
    }
    while (mostBytes != null) {
      final used = await _db.usedBytes();
      final count = await _db.messageCount().getSingle();
      if (used <= mostBytes || count == 0) break;
      // We go below the limit, so the next message does not end up here again.
      final surplus = 1 - 0.9 * mostBytes / used;
      final newestToDrop = await _db
          .timeOfMessage((count * surplus).floor())
          .getSingle();
      deleted += await _dropBefore(newestToDrop + 1);
    }
    if (deleted == 0) return;
    await _db.dropGapsBelowHistory();
    await _giveSpaceBack();
  }

  static const _mostWaitingEdits = 1000;

  bool _keeps(Keeping keeping) => _isInMemory || keeping == Keeping.saved;

  bool _mayChangeAnything(ChatWrites writes) =>
      _keeps(writes.keeping) ||
      _redactionsIn(writes).isNotEmpty ||
      writes.confirmed.isNotEmpty ||
      writes.gap != null ||
      (writes.keeping == Keeping.historyOff && writes.messages.isNotEmpty);

  static List<ModelChangeMessageEdited> _redactionsIn(ChatWrites writes) => [
    for (final change in writes.edits)
      if (isRedaction(change.edit)) change,
  ];

  Future<ChatChanges?> _applyTo(ChatWrites writes, ApplyEdit applyEdit) async {
    final keeps = _keeps(writes.keeping);
    final chat = keeps
        ? await _addChat(writes.chat)
        : await _db.findChat(writes.chat);
    if (chat == null) return null;

    final range = await _db.knownRange(chat.id).getSingle();
    final gapsAfter = keeps ? _gapsAfter : _gapsAfterUnsaved;
    await _changeGaps(chat.id, (gaps) => gapsAfter(writes, range, gaps));

    final messages = keeps ? writes.messages : const <ChatMessage>[];
    final edits = keeps ? writes.edits : _redactionsIn(writes);
    if (messages.isEmpty && edits.isEmpty) return null;

    final newestId = await _db.newestRowId().getSingle() ?? 0;
    final merge = await _merge(
      writes.chat,
      chat.id,
      messages,
      edits,
      applyEdit,
      isPage: writes.page != null,
    );
    await _saveMerge(chat, merge, savesWaiting: keeps);
    if (merge.removesText) _isJournalStale = true;

    return ChatChanges(
      writes.chat,
      added: messages.isEmpty
          ? const []
          : await _db.messagesAddedAfter(newestId, chat.id).get(),
      edited: merge.edited,
    );
  }

  Future<ChatMerge> _merge(
    ChatKey key,
    int chat,
    List<ChatMessage> messages,
    List<ModelChangeMessageEdited> edits,
    ApplyEdit applyEdit, {
    required bool isPage,
  }) async {
    final arriving = jsonEncode([
      for (final message in messages) ?message.msgid,
    ]);
    final mentioned = jsonEncode([
      for (final message in messages) ...[?message.msgid, ?message.replyTo],
      for (final edit in edits) edit.msgid,
    ]);
    final times = jsonEncode([
      for (final message in messages) message.key.timeMs,
    ]);
    final waiting = await _db.waitingEditsFor(chat, arriving).get();
    if (waiting.isNotEmpty) await _db.dropWaitingEdits(chat, arriving);

    final merge = ChatMerge(
      saved: [
        ...await _db.messagesWithIds(chat, mentioned).get(),
        ...await _db.messagesAt(chat, times).get(),
      ],
      waiting: [
        for (final WaitingEdit(:msgid, :edit) in waiting)
          ModelChangeMessageEdited(
            target: key.target,
            msgid: msgid,
            edit: edit,
          ),
      ],
      applyEdit: applyEdit,
      isPage: isPage,
    );
    messages.forEach(merge.add);
    edits.forEach(merge.edit);
    return merge;
  }

  Future<void> _saveMerge(
    ChatRow chat,
    ChatMerge merge, {
    required bool savesWaiting,
  }) async {
    final redacted = merge.redactedWhileWaiting;
    if (redacted.isNotEmpty) {
      await _db.dropWaitingEdits(chat.id, jsonEncode(redacted.toList()));
    }
    await _db.batch((batch) {
      batch.insertAll(_db.messages, [
        for (final message in merge.added) _rowOf(message, chat, merge),
      ]);
      for (final SavedMessage(:id, :message) in merge.edited) {
        batch.update(
          _db.messages,
          message.redacted == null
              ? MessagesCompanion(
                  message: Value(message),
                  msgid: Value(message.msgid),
                )
              : MessagesCompanion(
                  message: Value(message),
                  msgid: Value(message.msgid),
                  words: const Value(''),
                  marks: const Value(''),
                  unreadWeight: const Value(0),
                ),
          where: (table) => table.id.equals(id),
        );
      }
      if (savesWaiting) {
        batch.insertAll(_db.waitingEdits, [
          for (final waiting in merge.stillWaiting)
            if (isRedaction(waiting.edit) || !redacted.contains(waiting.msgid))
              WaitingEditsCompanion.insert(
                chat: chat.id,
                msgid: waiting.msgid,
                edit: waiting.edit,
                isRedaction: isRedaction(waiting.edit),
              ),
        ]);
      }
    });
    if (savesWaiting && merge.stillWaiting.isNotEmpty) {
      for (final isRedaction in [true, false]) {
        await _db.keepNewestWaitingEdits(
          chat.id,
          isRedaction,
          _mostWaitingEdits,
        );
      }
    }
  }

  static MessagesCompanion _rowOf(
    ChatMessage message,
    ChatRow chat,
    ChatMerge merge,
  ) {
    final repliesToMe = !message.own && merge.isOwn(message.replyTo);
    final (:words, :marks) = indexedTextOf(
      message,
      chat: chat.id,
      network: chat.network,
      repliesToMe: repliesToMe,
    );
    final counts =
        isSpoken(message.kind) && !message.own && message.redacted == null;
    return MessagesCompanion.insert(
      chat: chat.id,
      timeMs: message.key.timeMs,
      msgid: Value(message.msgid),
      message: message,
      unreadWeight: switch (counts) {
        false => 0,
        true => message.mentionsMe || repliesToMe ? 2 : 1,
      },
      words: words,
      marks: marks,
    );
  }

  static HistoryGaps _gapsAfter(
    ChatWrites writes,
    KnownRangeResult range,
    HistoryGaps gaps,
  ) {
    final KnownRangeResult(:oldestMs, :newestMs) = range;
    var result = gaps;
    if (writes.gap case final gap?) {
      result = result.recorded(gap);
      assert(
        newestMs == null ||
            newestMs < gap.toMs ||
            '${result.all}' == '${gaps.all}',
        'the gap came after messages behind it',
      );
    }
    if (writes.page case ServerPage(:final covered, :final isEmpty)) {
      if (newestMs != null && covered.fromMs > newestMs) {
        result = result.recorded((fromMs: newestMs, toMs: covered.fromMs));
      }
      if (oldestMs != null && covered.toMs < oldestMs) {
        result = result.recorded((fromMs: covered.toMs, toMs: oldestMs));
      }
      result = isEmpty ? result.lost(covered) : result.filled(covered);
    }
    return result;
  }

  /// Messages that came while saving was off are missing once it is on again.
  static HistoryGaps _gapsAfterUnsaved(
    ChatWrites writes,
    KnownRangeResult range,
    HistoryGaps gaps,
  ) {
    final newestMs = range.newestMs;
    if (newestMs == null) return gaps;
    var result = gaps;
    if (writes.gap case final gap?) result = result.recorded(gap);
    final unsaved = [
      if (writes.keeping == Keeping.historyOff)
        for (final ChatMessage(key: MessageKey(:timeMs), :historical)
            in writes.messages)
          if (!historical || timeMs > newestMs) timeMs,
    ];
    if (unsaved.isEmpty) return result;
    return result.recorded((
      fromMs: min(newestMs, unsaved.reduce(min) - 1),
      toMs: unsaved.reduce(max) + 1,
    ));
  }

  Future<void> _changeGaps(
    int chat,
    HistoryGaps Function(HistoryGaps gaps) change,
  ) async {
    final before = await _db.readGaps(chat);
    final after = change(before);
    if (identical(before, after)) return;
    await _db.dropGapsOf(chat);
    await _db.batch(
      (batch) => batch.insertAll(_db.gaps, [
        for (final gap in after.all)
          GapsCompanion.insert(
            chat: chat,
            afterMs: gap.afterMs,
            beforeMs: gap.beforeMs,
            isLost: gap.isLost,
          ),
      ]),
    );
  }

  Future<ChatRow> _addChat(ChatKey chat) async {
    if (await _db.findChat(chat) case final known?) return known;
    final (network: (:address, :login, :bouncerNetwork), :target) = chat;
    await _db.addNetworkRow(address, login, bouncerNetwork);
    await _db.addChat((await _db.networkIdOf(chat.network))!, target);
    return (await _db.findChat(chat))!;
  }

  Future<void> _clear(int chat) => _db.transaction(() async {
    await _db.deleteMessages((table) => table.chat.equals(chat));
    await _db.dropGapsOf(chat);
    await _db.dropWaitingEditsOf(chat);
    await _db.dropSendsOf(chat);
  });

  Future<int> _dropBefore(int timeMs) =>
      _db.deleteMessages((table) => table.timeMs.isSmallerThanValue(timeMs));

  Future<void> _giveSpaceBack() async {
    await _db.customStatement('PRAGMA incremental_vacuum');
    _isJournalStale = true;
    await _emptyJournal();
  }

  Future<void> _emptyJournal() async {
    if (!_isJournalStale) return;
    try {
      final row = await _db
          .customSelect('PRAGMA wal_checkpoint(TRUNCATE)')
          .getSingle();
      _isJournalStale = row.read<int>('busy') != 0;
    } on DriftRemoteException {
      // The messages are saved by now, and the next write tries this again.
    }
  }

  static void _deleteIfThere(File file) {
    if (file.existsSync()) file.deleteSync();
  }
}
