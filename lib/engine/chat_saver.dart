import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/isolate.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/db/history_writer.dart';
import 'package:obby_mobile/engine/encryption.dart';
import 'package:obby_mobile/engine/keeping.dart';
import 'package:sqlite3/common.dart';

/// All of the error that may leave the history, since the rest can quote
/// messages.
int sqliteCodeOf(DriftRemoteException error) => switch (error.remoteCause) {
  SqliteException(:final resultCode) => resultCode,
  _ => SqlError.SQLITE_ERROR,
};

/// Saves the chats of one server in the order things happened.
///
/// One write runs at a time and takes all that came during the one before it,
/// so a burst costs few writes, and the servers take turns.
final class ChatSaver {
  new({
    required this._disk,
    required this._memory,
    required this._network,
    required this.casemapping,
    required this.channelPrefixes,
    required this.keepsHistory,
    required this._onSaved,
    required this._onFailure,
  });

  final HistoryStore _disk;

  /// Holds the chats that may not reach the disk.
  final HistoryStore _memory;
  final NetworkKey _network;
  final void Function(List<ChatChanges> changes) _onSaved;

  /// Gets SQLite's result code, or null when saving works again.
  final void Function(int? code) _onFailure;

  String casemapping;
  String channelPrefixes;
  bool keepsHistory;

  final EncryptedChats encrypted = EncryptedChats();
  bool areKeysKnown = false;

  static const _mostWaiting = 2000;
  static const _pauseAfterFailure = Duration(seconds: 5);

  /// The disk is full or busy, which can pass.
  static const Set<int> _passingFailures = {
    SqlError.SQLITE_BUSY,
    SqlError.SQLITE_IOERR,
    SqlError.SQLITE_FULL,
    SqlError.SQLITE_CANTOPEN,
  };

  List<_Step> _steps = [];
  int _waiting = 0;
  Future<void>? _saving;
  Future<void> _write = Future.value();
  int? _failure;
  bool _isClosed = false;
  final Map<int, String> _sends = {};

  /// Completes when there is room for more. It takes about as long as one
  /// write, and never waits for a disk that refuses.
  Future<void> hasRoom() async {
    while (_waiting > _mostWaiting && _failure == null) {
      await _write;
    }
  }

  /// Ends when everything is saved, or when the disk refuses it.
  Future<void> close() async {
    _isClosed = true;
    await _saving;
  }

  void addMessage(String target, ChatMessage message) {
    _liveIn(target).messages.add(message);
    _saveSoon();
  }

  void addEdit(ModelChangeMessageEdited change) {
    _liveIn(change.target).edits.add(change);
    _saveSoon();
  }

  void addGap(ObbyEventHistoryGap gap) => _addWrites(
    ChatWrites(
      _keyOf(gap.target),
      _keepingOf(gap.target),
      gap: (fromMs: gap.afterMs, toMs: gap.beforeMs),
    ),
  );

  void addPage(ObbyEventHistoryPage page) {
    final keeping = _keepingOf(page.target);
    _addWrites(
      ChatWrites(
        _keyOf(page.target),
        keeping,
        messages: [
          for (final message in page.messages)
            if (message.encryption == null || keeping != Keeping.saved) message,
        ],
        edits: [
          for (final HistoryEdit(:msgid, :edit) in page.edits)
            ModelChangeMessageEdited(
              target: page.target,
              msgid: msgid,
              edit: edit,
            ),
        ],
        page: _stretchOf(page),
      ),
    );
  }

  void addSend(CommandSend command) {
    _sends[command.id] = command.target;
    final timeMs = DateTime.now().millisecondsSinceEpoch;
    _change(
      command.target,
      (write, chat, keeping) =>
          write.addSend(chat, keeping, timeMs: timeMs, command: command),
    );
  }

  void confirmSend(int id) {
    final target = _sends.remove(id);
    if (target == null) return;
    _liveIn(target).confirmed.add(id);
    _saveSoon();
  }

  void failSend(int id, SendFailure reason) {
    final target = _sends.remove(id);
    if (target == null) return;
    final failure = jsonEncode(reason.toJson());
    _change(target, (write, _, _) => write.failSend(id, failure));
  }

  void markRead(String target, ReadMarker marker) {
    final timeMs = switch (marker) {
      ReadMarkerNotTold() => null,
      ReadMarkerNeverRead() => 0,
      ReadMarkerAt(:final timeMs) => timeMs,
    };
    if (timeMs == null) return;
    _change(
      target,
      (write, chat, keeping) => write.markRead(chat, keeping, timeMs),
    );
  }

  void renameChat(String from, String to) {
    final target = _fold(to);
    _change(from, (write, chat, _) => write.renameChat(chat, target));
  }

  CaseFolded _fold(String name) =>
      ObbyClient.fold(name, casemapping: casemapping);

  ChatKey _keyOf(String name) => (network: _network, target: _fold(name));

  Keeping _keepingOf(String name) => keepingFor(
    _fold(name),
    keepsHistory: keepsHistory,
    encrypted: encrypted,
    areKeysKnown: areKeysKnown,
    channelPrefixes: channelPrefixes,
    fold: _fold,
  );

  _Writes get _lastWrites {
    if (_steps.lastOrNull case final _Writes writes) return writes;
    final writes = _Writes();
    _steps.add(writes);
    return writes;
  }

  _Live _liveIn(String name) {
    _waiting++;
    final writes = _lastWrites;
    final chat = _keyOf(name);
    final keeping = _keepingOf(name);
    if (writes.live[chat.target] case final live?
        when live.keeping == keeping) {
      return live;
    }
    final live = writes.live[chat.target] = _Live(keeping);
    writes.all.add(
      ChatWrites(
        chat,
        keeping,
        messages: live.messages,
        edits: live.edits,
        confirmed: live.confirmed,
      ),
    );
    return live;
  }

  void _addWrites(ChatWrites writes) {
    _waiting += writes.messages.length + 1;
    _lastWrites
      ..all.add(writes)
      // What comes after this belongs behind it.
      ..live.remove(writes.chat.target);
    _saveSoon();
  }

  void _change(
    String name,
    Future<void> Function(HistoryWriter write, ChatKey chat, Keeping keeping)
    change,
  ) {
    final chat = _keyOf(name);
    final keeping = _keepingOf(name);
    _steps.add(_Change((write) => change(write, chat, keeping), keeping));
    _waiting++;
    _saveSoon();
  }

  void _saveSoon() => _saving ??= _saveAll();

  Future<void> _saveAll() async {
    // The rest of this input belongs in the same write.
    await null;
    while (_steps.isNotEmpty) {
      final steps = _steps;
      _steps = [];
      _waiting = 0;
      await (_write = _saveSteps(steps));
    }
    _saving = null;
  }

  Future<void> _saveSteps(List<_Step> steps) async {
    for (final step in steps) {
      final changes = <ChatChanges>[];
      switch (step) {
        case _Writes(:final all):
          final unsaved = [
            for (final writes in all)
              if (writes.keeping != Keeping.saved) writes,
          ];
          for (final (store, writes) in [(_disk, all), (_memory, unsaved)]) {
            changes.addAll(
              await _untilSaved(
                    () => store.write.apply(writes, applyEdit: _applyEdit),
                  ) ??
                  const [],
            );
          }
        case _Change(:final run, :final keeping):
          await _untilSaved(() => run(_disk.write));
          if (keeping != Keeping.saved) {
            await _untilSaved(() => run(_memory.write));
          }
      }
      _onSaved(changes);
    }
  }

  ChatMessage _applyEdit(ChatMessage message, MessageEdit edit) =>
      ObbyClient.edited(message, edit, casemapping: casemapping);

  /// Repeats a write that a full disk refuses, and gives up on one that can
  /// never work.
  Future<T?> _untilSaved<T>(Future<T> Function() write) async {
    while (true) {
      try {
        final result = await write();
        if (_failure != null) _onFailure(_failure = null);
        return result;
      } on DriftRemoteException catch (error) {
        final code = sqliteCodeOf(error);
        _onFailure(code);
        _failure = code;
        if (_isClosed || !_passingFailures.contains(code)) return null;
      }
      await Future<void>.delayed(_pauseAfterFailure);
    }
  }

  /// The engine leaves out both ends of a stretch, the history includes them.
  static ServerPage _stretchOf(ObbyEventHistoryPage page) {
    final fromMs = page.afterMs + 1;
    return (
      covered: (fromMs: fromMs, toMs: max(fromMs, page.beforeMs - 1)),
      isEmpty: page.isEmpty,
    );
  }
}

sealed class _Step;

/// Writes that go to the disk together.
final class _Writes extends _Step {
  final List<ChatWrites> all = [];

  /// The chats among them that take what happens now.
  final Map<CaseFolded, _Live> live = {};
}

final class _Live {
  new(this.keeping);

  final Keeping keeping;
  final List<ChatMessage> messages = [];
  final List<ModelChangeMessageEdited> edits = [];
  final List<int> confirmed = [];
}

final class _Change extends _Step {
  new(this.run, this.keeping);

  final Future<void> Function(HistoryWriter write) run;
  final Keeping keeping;
}
