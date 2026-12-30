import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:obby_mobile/data/db/damaged_file.dart';
import 'package:obby_mobile/data/db/history_database.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/db/history_writer.dart';

/// Reaches an open history from another isolate.
typedef HistoryPorts = ({SendPort reader, SendPort writer});

/// The saved history of every chat. SQLite runs on isolates of its own, one for
/// writing and one for reading, so a long write never holds up a read.
///
/// One isolate opens the file and the others [connect] to it. A
/// [SqliteException] holds the text of messages, so only its result code may be
/// logged.
final class HistoryStore {
  new _(
    this.ports,
    HistoryDatabase reader,
    HistoryDatabase writer, {
    this.damaged,
  }) : read = HistoryReader(reader),
       write = HistoryWriter(writer, isInMemory: reader == writer),
       _databases = {reader, writer};

  /// Opens [file], which has to sit in a folder that no backup copies.
  ///
  /// A damaged file is set aside as [damaged] and a new history is started. We
  /// can also find the damage while the app runs, and then the next start does
  /// this.
  /// Throws [HistoryTooNewException] and leaves the file alone when a newer app
  /// wrote it.
  static Future<HistoryStore> open(File file) async {
    try {
      return await _open(file, damaged: setAsideWhenMarked(file));
    } on DriftRemoteException catch (error) {
      switch (_causeOf(error)) {
        case HistoryTooNewException():
          throw const HistoryTooNewException();
        case final SqliteException cause when isDamage(cause):
          return await _open(file, damaged: setAside(file));
        default:
          rethrow;
      }
    }
  }

  /// A history that is gone when it is closed. It holds the chats that may not
  /// be saved, and its ids never equal an id from the disk.
  static Future<HistoryStore> openInMemory() async {
    final port = (await DriftIsolate.spawn(_openMemory)).connectPort;
    final database = await _connect(port);
    await database.startWithHighIds();
    return HistoryStore._((reader: port, writer: port), database, database);
  }

  /// Uses a history that another isolate has opened.
  static Future<HistoryStore> connect(HistoryPorts ports) async {
    final writer = await _connect(ports.writer);
    final reader = ports.reader == ports.writer
        ? writer
        : await _connect(ports.reader);
    return HistoryStore._(ports, reader, writer);
  }

  final HistoryReader read;
  final HistoryWriter write;

  /// Send these to another isolate and [connect] there.
  final HistoryPorts ports;

  /// The unreadable file that was found in place of the history.
  final File? damaged;

  final Set<HistoryDatabase> _databases;

  /// Disconnects this isolate.
  Future<void> close() async {
    for (final database in _databases) {
      // drift gives the lock of the last read back a moment after that read
      // returns, and closing before then fails.
      await database.customSelect('SELECT 1').get();
      await database.close();
    }
  }

  /// Closes the history for every isolate.
  Future<void> closeForAll() async {
    await close();
    for (final port in {ports.reader, ports.writer}) {
      await _isolateAt(port).shutdownAll();
    }
  }

  static Future<HistoryStore> _open(File file, {required File? damaged}) async {
    await file.parent.create(recursive: true);
    final path = file.path;
    final writing = await DriftIsolate.spawn(() => _openWriter(path));
    final reading = await DriftIsolate.spawn(() => _openReader(path));
    try {
      final writer = await _connect(writing.connectPort);
      final reader = await _connect(reading.connectPort);
      return HistoryStore._(
        (reader: reading.connectPort, writer: writing.connectPort),
        reader,
        writer,
        damaged: damaged,
      );
    } on DriftRemoteException {
      await writing.shutdownAll();
      await reading.shutdownAll();
      rethrow;
    }
  }

  static Future<HistoryDatabase> _connect(SendPort port) async {
    // Each isolate needs its own instance over the one shared connection.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final database = HistoryDatabase(await _isolateAt(port).connect());
    await database.customSelect('SELECT count(*) FROM networks').get();
    return database;
  }

  static DriftIsolate _isolateAt(SendPort port) =>
      DriftIsolate.fromConnectPort(port, serialize: false);

  static QueryExecutor _openWriter(String path) => NativeDatabase(
    File(path),
    setup: setUpHistory,
  ).interceptWith(DamageWatch(File(path)));

  static QueryExecutor _openReader(String path) => NativeDatabase(
    File(path),
    enableMigrations: false,
    setup: (database) {
      setUpHistory(database);
      database.execute('PRAGMA query_only = ON');
    },
  ).interceptWith(DamageWatch(File(path)));

  static QueryExecutor _openMemory() =>
      NativeDatabase.memory(setup: setUpHistory);

  static Object _causeOf(Object error) =>
      error is DriftRemoteException ? _causeOf(error.remoteCause) : error;
}
