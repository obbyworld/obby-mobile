import 'dart:async';

import 'package:drift/drift.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/engine_json.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:sqlite3/common.dart';

part 'history_database.g.dart';

/// A newer version of the app wrote this history. Nothing in it was changed.
class HistoryTooNewException implements Exception {
  const new();
}

/// This isolate has closed the history, or is about to.
class HistoryClosedException implements Exception {
  const new();
}

/// The tables of the saved history. Everything outside this folder goes through
/// `HistoryStore`.
@DriftDatabase(include: {'history.drift'})
class HistoryDatabase extends _$HistoryDatabase {
  new(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await customStatement(
        'INSERT INTO message_index (message_index, rank) '
        "VALUES ('secure-delete', 1)",
      );
    },
    onUpgrade: (migrator, from, to) async {
      if (from > to) throw const HistoryTooNewException();
      if (from < 2 && !await _hasCaughtUpMs()) {
        await migrator.addColumn(networks, networks.caughtUpMs);
      }
    },
  );

  /// drift saves the version only after the update, so the app can have stopped
  /// between the two.
  Future<bool> _hasCaughtUpMs() async => (await customSelect(
    "SELECT 1 FROM pragma_table_info('networks') WHERE name = 'caught_up_ms'",
  ).get()).isNotEmpty;

  /// A full disk makes SQLite roll back by itself, and drift then fails to do
  /// it again. We throw what the disk said, as for every other refusal.
  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) async {
    try {
      return await super.transaction(action, requireNew: requireNew);
    } on CouldNotRollBackException catch (error) {
      Error.throwWithStackTrace(error.cause, error.originalStackTrace);
    }
  }

  Future<void>? _closing;

  /// Ends what was begun. Everything after that throws a
  /// [HistoryClosedException].
  @override
  Future<void> close() => _closing ??= _close(
    // drift gives the lock of the last read back a moment after that read
    // returns, and closing before then fails.
    customSelect('SELECT 1').get(),
  );

  Future<void> _close(Future<void> lastRead) async {
    await lastRead;
    await super.close();
  }

  /// drift calls this before each query and each transaction, but not for what
  /// is inside a transaction.
  @override
  Future<T> doWhenOpened<T>(FutureOr<T> Function(QueryExecutor e) fn) =>
      _closing == null
      ? super.doWhenOpened(fn)
      : Future.error(const HistoryClosedException(), StackTrace.current);

  Future<int?> networkIdOf(NetworkKey network) => networkId(
    network.address,
    network.login,
    network.bouncerNetwork,
  ).getSingleOrNull();

  Future<ChatRow?> findChat(ChatKey chat) async {
    final network = await networkIdOf(chat.network);
    if (network == null) return null;
    return await chatRow(network, chat.target).getSingleOrNull();
  }

  Future<HistoryGaps> readGaps(int chat) async =>
      HistoryGaps(await gapsOf(chat).get());

  Future<int> usedBytes() async {
    final row = await customSelect(
      'SELECT (page_count - freelist_count) * page_size AS bytes '
      'FROM pragma_page_count, pragma_freelist_count, pragma_page_size',
    ).getSingle();
    return row.read<int>('bytes');
  }

  /// Deletes the messages that match and returns how many did.
  ///
  /// Taking one message out of the search index is slow, so for many of them
  /// we build the index again from what is left.
  Future<int> deleteMessages(Expression<bool> Function(Messages table) match) =>
      transaction(() async {
        final total = countAll();
        final count =
            await (selectOnly(messages)
                  ..addColumns([total])
                  ..where(match(messages)))
                .map((row) => row.read(total)!)
                .getSingle();
        final deletion = delete(messages)..where(match);
        if (count <= _mostSingleDeletes) return await deletion.go();
        await customStatement('DROP TRIGGER unindex_removed_message');
        await deletion.go();
        await customStatement(
          "INSERT INTO message_index (message_index) VALUES ('rebuild')",
        );
        await createMigrator().createTrigger(unindexRemovedMessage);
        return count;
      });

  static const _mostSingleDeletes = 2000;

  /// Makes the ids of this database start above those of any history on disk.
  Future<void> startWithHighIds() => customStatement(
    'INSERT INTO sqlite_sequence (name, seq) '
    "VALUES ('messages', 1 << 40), ('sends', 1 << 40)",
  );
}

/// Prepares a connection before anything is read from it.
void setUpHistory(CommonDatabase database) => database
  // The statements after this one already need a lock.
  ..execute('PRAGMA busy_timeout = 30000')
  // This one only has an effect while the file is empty.
  ..execute('PRAGMA auto_vacuum = INCREMENTAL')
  ..execute('PRAGMA journal_mode = WAL')
  ..execute('PRAGMA synchronous = NORMAL')
  ..execute('PRAGMA foreign_keys = ON')
  ..execute('PRAGMA secure_delete = ON')
  ..execute('PRAGMA temp_store = MEMORY');
