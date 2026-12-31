import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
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

  /// Keeps what we are about to send, so a stop of the app does not lose it.
  Future<void> addSend(
    ChatKey chat, {
    required int timeMs,
    required CommandSend command,
    required bool isPrivate,
  }) => _db.transaction(() async {
    final row = await _addChat(chat);
    await _db
        .into(_db.sends)
        .insert(
          SendsCompanion.insert(
            id: Value(command.id),
            chat: row.id,
            timeMs: timeMs,
            command: command,
            isPrivate: isPrivate,
          ),
        );
  });

  Future<void> failSend(int id, String failure) => _db.failSend(failure, id);

  /// Call once at the start of the app, when nothing can be on its way.
  Future<void> failUnfinishedSends(String failure) =>
      _db.failUnfinishedSends(failure);

  Future<void> removeSend(int id) => _db.removeSends(jsonEncode([id]));

  /// Lets a chat keep its history under a new name. When that name already has
  /// a history, both stay as they are and this is false.
  Future<bool> renameChat(ChatKey chat, CaseFolded target) =>
      _db.transaction(() async {
        final taken = (network: chat.network, target: target);
        if (await _db.findChat(taken) != null) return false;
        final row = await _db.findChat(chat);
        if (row != null) await _db.renameChat(target, row.id);
        return true;
      });

  /// Keeps the history of one network under another key, unless that one has a
  /// history.
  Future<void> moveHistory(NetworkKey from, NetworkKey to) =>
      _db.transaction(() async {
        await _db.dropNetworkWithoutChats(
          to.address,
          to.login,
          to.bouncerNetwork,
        );
        await _db.moveHistory(
          to.address,
          to.login,
          to.bouncerNetwork,
          from.address,
          from.login,
          from.bouncerNetwork,
        );
      });

  /// Keeps until when we know everybody who wrote to us.
  Future<void> saveCaughtUp(NetworkKey network, int atMs) =>
      _db.transaction(() async {
        final (:address, :login, :bouncerNetwork) = network;
        await _db.addNetworkRow(address, login, bouncerNetwork);
        await _db.saveCaughtUp(atMs, address, login, bouncerNetwork);
      });

  /// Deletes what was said in a chat and keeps its read position.
  Future<void> clearChat(ChatKey chat) async {
    final row = await _db.findChat(chat);
    if (row == null) return;
    await _clear(row.id);
    await _giveSpaceBack();
  }

  /// Forgets a chat, unless something of it is saved. Returns whether nothing
  /// is.
  Future<bool> dropEmptyChat(ChatKey chat) async {
    final isEmpty = await _db.transaction(() async {
      final row = await _db.findChat(chat);
      if (row == null) return true;
      final KnownRangeResult(:newestMs) = await _db
          .knownRange(row.id)
          .getSingle();
      if (newestMs != null) return false;
      if ((await _db.sendsOf(row.id).get()).isNotEmpty) return false;
      await (_db.delete(
        _db.chats,
      )..where((table) => table.id.equals(row.id))).go();
      return true;
    });
    if (isEmpty) await _giveSpaceBack();
    return isEmpty;
  }

  /// Forgets a server. Remove the server itself only after this is done, so an
  /// interrupted call can be repeated.
  Future<void> clearServer(NetworkKey network) async {
    final id = await _db.networkIdOf(network);
    if (id == null) return await _deleteDamaged();
    for (final chat in await _db.chatsOf(id).get()) {
      await _clear(chat.id);
    }
    await _db.dropNetworkRow(id);
    await _giveSpaceBack();
    await _deleteDamaged();
  }

  /// Deletes what was said in every chat and keeps their read positions, or
  /// what the servers send again would count as unread.
  Future<void> clearEverything() async {
    await _db.deleteMessages((_) => const Constant(true));
    await _db.forgetCaughtUp();
    await _db.batch((batch) {
      batch
        ..deleteAll(_db.gaps)
        ..deleteAll(_db.waitingEdits)
        ..deleteAll(_db.sends);
    });
    await _giveSpaceBack();
    await _deleteDamaged();
  }

  /// Deletes the oldest messages of all chats until the history is within
  /// [mostBytes].
  Future<void> trim(int mostBytes) async {
    var deleted = 0;
    while (true) {
      final used = await _db.usedBytes();
      final count = await _db.messageCount().getSingle();
      if (used <= mostBytes || count == 0) break;
      // We go below the limit, so the next message does not end up here again.
      final surplus = 1 - 0.9 * mostBytes / used;
      final newestToDrop = await _db
          .timeOfMessage((count * surplus).floor())
          .getSingle();
      deleted += await _db.deleteMessages(
        (table) => table.timeMs.isSmallerOrEqualValue(newestToDrop),
      );
    }
    if (deleted == 0) return;
    await _db.dropGapsBelowHistory();
    await _giveSpaceBack();
  }

  /// Begins to mark by new rules what waits for the reader on a network. Until
  /// [markPage] is at the end, the history knows that it is not marked. Returns
  /// false when it is marked by these rules already.
  Future<bool> beginMarking(NetworkKey network, MarkingRules rules) =>
      _db.transaction(() async {
        final id = await _db.networkIdOf(network);
        if (id == null) return false;
        final before = await _db.markedByRules(id).getSingleOrNull();
        if (before?.ignored == jsonEncode(rules.ignored) &&
            before?.words == jsonEncode(rules.words)) {
          return false;
        }
        await _db.forgetMarkedBy(id);
        return true;
      });

  /// Marks one page again and tells where the next one starts, or null at the
  /// end.
  Future<({List<ChatChanges> changes, MarkingPlace? next})> markPage(
    NetworkKey network,
    MarkingPlace place,
    MarkingRules rules,
    Mark mark,
  ) => _db.transaction(() async {
    const nothing = <ChatChanges>[];
    final id = await _db.networkIdOf(network);
    if (id == null) return (changes: nothing, next: null);
    final chat = await _db.chatFrom(id, place.chat).getSingleOrNull();
    if (chat == null) {
      await _db.saveMarkedBy(
        id,
        jsonEncode(rules.ignored),
        jsonEncode(rules.words),
      );
      return (changes: nothing, next: null);
    }
    final after = chat.id == place.chat ? place.after : null;
    final page = await _db
        .saidAfter(
          chat.id,
          after?.timeMs ?? chat.readMs ?? 0,
          after?.id ?? 0x7fffffffffffffff,
          _mostMarked,
        )
        .get();
    final edited = await _mark(page, mark);
    return (
      changes: [
        if (edited.isNotEmpty)
          (
            chat: (network: network, target: chat.target),
            added: const <SavedMessage>[],
            edited: edited,
          ),
      ],
      next: page.length < _mostMarked
          ? (chat: chat.id + 1, after: null)
          : (
              chat: chat.id,
              after: (timeMs: page.last.timeMs, id: page.last.id),
            ),
    );
  });

  Future<List<SavedMessage>> _mark(List<SaidMessage> page, Mark mark) async {
    final edited = <SavedMessage>[];
    await _db.batch((batch) {
      for (final SaidMessage(:id, :message, :unreadWeight, :marks) in page) {
        if (message == null || message.own) continue;
        final repliesToMe = repliesToMeBy(marks);
        final (:ignored, :mentionsMe) = mark(message, repliesToMe: repliesToMe);
        final isSame =
            ignored == message.ignored && mentionsMe == message.mentionsMe;
        final marked = isSame
            ? message
            : ChatMessage.fromJson({
                ...message.toJson(),
                'ignored': ignored,
                'mentions_me': mentionsMe,
              });
        final weight = _weightOf(marked, repliesToMe: repliesToMe);
        if (isSame && weight == unreadWeight) continue;
        edited.add(SavedMessage(id: id, message: marked));
        batch.update(
          _db.messages,
          MessagesCompanion(
            message: Value(marked),
            unreadWeight: Value(weight),
          ),
          where: (table) => table.id.equals(id),
        );
      }
    });
    return edited;
  }

  static const _mostMarked = 500;
  static const _mostWaitingEdits = 1000;

  static bool _mayChangeAnything(ChatWrites writes) =>
      writes.isKept ||
      _redactionsIn(writes).isNotEmpty ||
      writes.confirmed.isNotEmpty ||
      writes.gap != null ||
      writes.readMs != null ||
      writes.messages.isNotEmpty ||
      writes.replacements.isNotEmpty;

  static List<ModelChangeMessageEdited> _redactionsIn(ChatWrites writes) => [
    for (final change in writes.edits)
      if (isRedaction(change.edit)) change,
  ];

  Future<ChatChanges?> _applyTo(ChatWrites writes, ApplyEdit applyEdit) async {
    final keeps = writes.isKept;
    final chat = keeps
        ? await _addChat(writes.chat)
        : await _db.findChat(writes.chat);
    if (chat == null) return null;

    final readMs = writes.readMs;
    if (readMs != null) await _db.markRead(readMs, chat.id);
    final range = await _db.knownRange(chat.id).getSingle();
    final gapsAfter = keeps ? _gapsAfter : _gapsAfterUnsaved;
    Future<bool> changeGaps() =>
        _changeGaps(chat.id, (gaps) => gapsAfter(writes, range, gaps));

    final messages = keeps ? writes.messages : const <ChatMessage>[];
    final replacements = keeps ? writes.replacements : const <Replacement>[];
    final edits = keeps ? writes.edits : _redactionsIn(writes);
    if (messages.isEmpty && replacements.isEmpty && edits.isEmpty) {
      const none = <SavedMessage>[];
      return await changeGaps() || readMs != null
          ? (chat: writes.chat, added: none, edited: none)
          : null;
    }

    final newestId = await _db.newestRowId().getSingle() ?? 0;
    final merge = await _merge(
      writes.chat,
      chat.id,
      messages,
      writes.ids,
      replacements,
      edits,
      applyEdit,
      isPage: writes.page != null,
    );
    await _saveMerge(chat, merge, savesWaiting: keeps);
    await changeGaps();
    if (merge.removesText) _isJournalStale = true;

    return (
      chat: writes.chat,
      added: merge.added.isEmpty
          ? const <SavedMessage>[]
          : writes.ids.isNotEmpty
          ? [
              for (final (:message, :id) in merge.added)
                SavedMessage(id: id!, message: message),
            ]
          : await _db.messagesAddedAfter(newestId, chat.id).get(),
      edited: merge.edited,
    );
  }

  Future<ChatMerge> _merge(
    ChatKey key,
    int chat,
    List<ChatMessage> messages,
    List<int> ids,
    List<Replacement> replacements,
    List<ModelChangeMessageEdited> edits,
    ApplyEdit applyEdit, {
    required bool isPage,
  }) async {
    final all = [...messages, for (final it in replacements) it.message];
    final arriving = jsonEncode([for (final message in all) ?message.msgid]);
    final mentioned = jsonEncode([
      for (final message in all) ...[?message.msgid, ?message.replyTo],
      for (final edit in edits) edit.msgid,
    ]);
    final times = jsonEncode([
      for (final message in messages) message.key.timeMs,
      for (final it in replacements) it.key.timeMs,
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
    for (final (i, message) in messages.indexed) {
      merge.add(message, id: ids.elementAtOrNull(i));
    }
    replacements.forEach(merge.replace);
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
        for (final (:message, :id) in merge.added)
          _rowOf(message, chat, merge, id: id),
      ]);
      for (final SavedMessage(:id, :message) in merge.edited) {
        if (merge.renewed.contains(id)) {
          // The search index only follows a row that comes and goes.
          batch
            ..deleteWhere(_db.messages, (table) => table.id.equals(id))
            ..insert(_db.messages, _rowOf(message, chat, merge, id: id));
          continue;
        }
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
    ChatMerge merge, {
    required int? id,
  }) {
    final repliesToMe = !message.own && merge.isOwn(message.replyTo);
    final (:words, :marks) = indexedTextOf(
      message,
      chat: chat.id,
      network: chat.network,
      repliesToMe: repliesToMe,
    );
    return MessagesCompanion.insert(
      id: Value.absentIfNull(id),
      chat: chat.id,
      timeMs: message.key.timeMs,
      msgid: Value(message.msgid),
      message: message,
      unreadWeight: _weightOf(message, repliesToMe: repliesToMe),
      words: words,
      marks: marks,
    );
  }

  static int _weightOf(ChatMessage message, {required bool repliesToMe}) =>
      switch (message) {
        ChatMessage(own: true) ||
        ChatMessage(ignored: true) ||
        ChatMessage(redacted: _?) => 0,
        _ when !isSpoken(message.kind) => 0,
        _ when repliesToMe => 3,
        _ => message.mentionsMe ? 2 : 1,
      };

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
    if (writes.page case (:final covered, :final isEmpty)) {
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

  /// Messages we may not save are missing once we may again.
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

  /// Returns false when they stay as they are.
  Future<bool> _changeGaps(
    int chat,
    HistoryGaps Function(HistoryGaps gaps) change,
  ) async {
    final before = await _db.readGaps(chat);
    var after = change(before);
    await _writeGaps(chat, before, after);
    if (after.all.isEmpty) return before.all.isNotEmpty;
    // A reader stops at a gap, and would never see a message inside it.
    final changed = after;
    for (final timeMs in await _db.timesInGaps(chat).get()) {
      after = after.filled((fromMs: timeMs, toMs: timeMs));
    }
    await _writeGaps(chat, changed, after);
    return !_isSame(before, after);
  }

  static bool _isSame(HistoryGaps one, HistoryGaps other) =>
      const ListEquality<HistoryGap>().equals(one.all, other.all);

  Future<void> _writeGaps(int chat, HistoryGaps before, HistoryGaps now) async {
    if (_isSame(before, now)) return;
    await _db.dropGapsOf(chat);
    await _db.batch(
      (batch) => batch.insertAll(_db.gaps, [
        for (final gap in now.all)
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
    } on HistoryClosedException {
      // SQLite empties it when the last connection closes.
    }
  }

  /// A history we set aside still holds messages.
  Future<void> _deleteDamaged() async {
    if (_isInMemory) return;
    final file = await _db.customSelect('PRAGMA database_list').get();
    for (final damaged in damagedFilesOf(file.first.read('file'))) {
      if (damaged.existsSync()) damaged.deleteSync();
    }
  }
}
