import 'dart:io';

import 'package:drift/drift.dart';
import 'package:sqlite3/common.dart';

/// Where we set the history at [path] aside when it is damaged. We keep one.
List<File> damagedFilesOf(String path) => [
  for (final suffix in _suffixes) File('$path.damaged$suffix'),
];

const _suffixes = ['', '-wal', '-shm'];

File _markerOf(File file) => File('${file.path}.broken');

/// Moves [file] out of the way when an earlier start found damage in it.
File? setAsideWhenMarked(File file) =>
    _markerOf(file).existsSync() ? setAside(file) : null;

File setAside(File file) {
  final asides = damagedFilesOf(file.path);
  for (final (index, aside) in asides.indexed) {
    final part = File('${file.path}${_suffixes[index]}');
    if (aside.existsSync()) aside.deleteSync();
    if (part.existsSync()) part.renameSync(aside.path);
  }
  final marker = _markerOf(file);
  if (marker.existsSync()) marker.deleteSync();
  return asides.first;
}

bool isDamage(SqliteException error) =>
    error.resultCode == SqlError.SQLITE_CORRUPT ||
    error.resultCode == SqlError.SQLITE_NOTADB;

/// Marks the file when SQLite finds damage in it, for the next start.
class DamageWatch extends QueryInterceptor {
  new(this._file);

  final File _file;

  Future<T> _watch<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on SqliteException catch (error) {
      if (isDamage(error)) _markerOf(_file).createSync();
      rethrow;
    }
  }

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) => _watch(() => super.runBatched(executor, statements));

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => super.runCustom(executor, statement, args));

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => super.runInsert(executor, statement, args));

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => super.runDelete(executor, statement, args));

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => super.runUpdate(executor, statement, args));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => super.runSelect(executor, statement, args));

  @override
  Future<void> commitTransaction(TransactionExecutor inner) =>
      _watch(() => super.commitTransaction(inner));
}
