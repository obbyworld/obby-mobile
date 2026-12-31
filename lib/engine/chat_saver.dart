import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:drift/isolate.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/chat_merge.dart';
import 'package:obby_mobile/data/db/history_gaps.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/db/history_writer.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:sqlite3/common.dart';

/// All of the error that may leave the history, since the rest can quote
/// messages.
int sqliteCodeOf(DriftRemoteException error) => switch (error.remoteCause) {
  SqliteException(:final resultCode) => resultCode,
  _ => SqlError.SQLITE_ERROR,
};

/// Whether to save the chats, whom the reader ignores, and which words beside
/// their nick they want to hear of.
typedef SavingRules = ({
  bool keepsHistory,
  List<String> ignored,
  List<String> mentionWords,
});

/// Saves the chats of one server in the order things happened.
///
/// A chat stays on the disk alone until something in it may not be saved, or
/// the disk refuses it. From then on all of it also goes to the memory, and the
/// disk only notes what it misses.
///
/// One write runs at a time and takes all that came during the one before it,
/// so a burst costs few writes, and the servers take turns.
final class ChatSaver {
  new({
    required this._disk,
    required this._memory,
    required this._network,
    required this._inMemory,
    required this.casemapping,
    required this.rules,
    required this._mayKeep,
    required this._onSaved,
    this._missedOwner,
    this._pauseAfterRefusal = const Duration(seconds: 5),
  });

  final HistoryStore _disk;
  final HistoryStore _memory;
  final NetworkKey _network;

  /// The chats that are also in the memory.
  final Set<CaseFolded> _inMemory;

  /// The engine's answer to whether we may store what is written to a target.
  final bool Function(String target) _mayKeep;

  /// Also gets SQLite's result code when the disk was asked to save something.
  final void Function(List<ChatChanges> changes, int? diskResult) _onSaved;

  final Duration _pauseAfterRefusal;

  String casemapping;
  SavingRules rules;

  static const _mostWaiting = 2000;
  static const _mostMissed = 1000;
  static const _mostCopied = 1000;

  List<_Step> _steps = [];
  int _waiting = 0;
  Future<void>? _saving;
  Future<void> _write = Future.value();
  final Map<int, String> _sends = {};
  int? _diskResult;

  /// Runs while we leave the disk alone after it refused.
  Timer? _pause;

  /// What to tell the disk after the pause, in this order: whose history
  /// is ours now, the new names, and the rest by the newest names.
  NetworkKey? _missedOwner;
  final List<({ChatKey chat, CaseFolded target})> _missedNames = [];
  final Map<CaseFolded, ChatWrites> _missed = {};
  bool _isClosed = false;

  /// Whether the disk got every message that it may have.
  bool _isComplete = true;

  /// The marking that counts. An older one ends at its next page.
  Object? _marking;

  /// Completes when there is room for more, after about as long as one write.
  Future<void> hasRoom() async {
    while (_waiting > _mostWaiting) {
      await _write;
    }
  }

  /// Ends when nothing waits to be saved.
  Future<void> get idle async => await _saving;

  /// Ends when everything is saved, or when the disk refuses it.
  Future<void> close() async {
    _isClosed = true;
    _endPause();
    await _saving;
  }

  void addMessage(String target, ChatMessage message) =>
      _liveIn(target).messages.add(message);

  void replaceMessage(String target, Replacement replacement) =>
      _liveIn(target).replacements.add(replacement);

  void addEdit(ModelChangeMessageEdited change) =>
      _liveIn(change.target).edits.add(change);

  void addGap(ObbyEventHistoryGap gap) => _addPart(
    _Part(
      _keyOf(gap.target),
      isKept: _isKept(gap.target),
      gap: (fromMs: gap.afterMs, toMs: gap.beforeMs),
    ),
  );

  void addPage(ObbyEventHistoryPage page) => _addPart(
    _Part(
        _keyOf(page.target),
        isKept: _isKept(page.target),
        page: _stretchOf(page),
      )
      ..messages.addAll(page.messages)
      ..edits.addAll([
        for (final HistoryEdit(:msgid, :edit) in page.edits)
          ModelChangeMessageEdited(
            target: page.target,
            msgid: msgid,
            edit: edit,
          ),
      ]),
  );

  /// The server told us of everybody who wrote until [atMs]. With a message
  /// that is only in the memory, the next run has to ask about it again.
  void saveCaughtUp(int atMs) => _change(() async {
    if (_isComplete) {
      await _onDisk(() async {
        await _disk.write.saveCaughtUp(_network, atMs);
        return true;
      }, provesDisk: false);
    }
    return const [];
  });

  /// Runs [act] once all that came before is saved.
  void whenSaved(void Function() act) => _change(() async {
    act();
    return const [];
  });

  void addSend(CommandSend command) {
    final CommandSend(:id, :target, :file, :encryptedOnly) = command;
    _sends[id] = target;
    final chat = _keyOf(target);
    final timeMs = DateTime.now().millisecondsSinceEpoch;
    // The reader saw a lock, also when the encryption has ended since.
    final isPrivate = encryptedOnly == true || !_mayKeep(target);
    _changeBoth(
      chat,
      (write) => write.addSend(
        chat,
        timeMs: timeMs,
        command: command,
        isPrivate: isPrivate,
      ),
      // A file comes with the key it is encrypted with.
      isKept: file == null && !isPrivate && _isKept(target),
    );
  }

  void confirmSend(int id) {
    final target = _sends.remove(id);
    if (target != null) _liveIn(target).confirmed.add(id);
  }

  void failSend(int id, SendFailure reason) {
    final target = _sends.remove(id);
    if (target == null) return;
    final failure = jsonEncode(reason.toJson());
    _changeBoth(_keyOf(target), (write) => write.failSend(id, failure));
  }

  void markRead(String target, ReadMarker marker) {
    final timeMs = switch (marker) {
      ReadMarkerNotTold() => null,
      ReadMarkerNeverRead() => 0,
      ReadMarkerAt(:final timeMs) => timeMs,
    };
    if (timeMs != null) _liveIn(target).readMs = timeMs;
  }

  void renameChat(String from, String to) {
    final chat = _keyOf(from);
    final renamed = _keyOf(to);
    _sends.updateAll((_, name) => _keyOf(name) == chat ? to : name);
    _change(() async {
      if (await _isFree(renamed)) await _moveChat(chat, renamed);
      return [_touched(chat), _touched(renamed)];
    });
  }

  /// Marks again what waits for the reader, unless it is marked by the [rules]
  /// already. Each page is a step of its own, so what comes meanwhile is saved.
  void markUnread({required String nick}) {
    final (keepsHistory: _, :ignored, :mentionWords) = rules;
    final marking = (ignored: ignored, words: mentionWords);
    final newest = _marking = Object();
    // Also when newer rules came, since something can be marked by these.
    _change(() async {
      final left = <_Marking>[];
      for (final store in [_disk, _memory]) {
        final begun = await _in(
          store,
          () => store.write.beginMarking(_network, marking),
        );
        if (begun != true) continue;
        left.add((
          store: store,
          rules: marking,
          mark: _markBy(marking, nick: nick),
        ));
      }
      _markPage(newest, left, _firstPage);
      return const [];
    });
  }

  static const MarkingPlace _firstPage = (chat: 0, after: null);

  void _markPage(Object marking, List<_Marking> left, MarkingPlace place) {
    if (left.isEmpty) return;
    _change(() async {
      if (_isClosed || !identical(marking, _marking)) return const [];
      final (:store, :rules, :mark) = left.first;
      final page = await _in(
        store,
        () => store.write.markPage(_network, place, rules, mark),
      );
      final next = page?.next;
      _markPage(
        marking,
        next == null ? left.sublist(1) : left,
        next ?? _firstPage,
      );
      return page?.changes ?? const [];
    });
  }

  Future<T?> _in<T extends Object>(
    HistoryStore store,
    Future<T> Function() write,
  ) => identical(store, _disk) ? _onDisk(write, provesDisk: false) : write();

  Mark _markBy(MarkingRules rules, {required String nick}) {
    final isIgnored = <(String, String?, String?), bool>{};
    return (message, {required repliesToMe}) {
      final ChatMessage(:sender, :username, :host, :text) = message;
      return (
        ignored: isIgnored[(sender, username, host)] ??= rules.ignored.any(
          (mask) => ObbyClient.matchesMask(
            mask,
            sender,
            username: username,
            host: host,
            casemapping: casemapping,
          ),
        ),
        mentionsMe:
            repliesToMe ||
            [nick, ...rules.words].any(
              (word) =>
                  ObbyClient.mentions(text, word, casemapping: casemapping),
            ),
      );
    };
  }

  /// Two chats that become one by name keep their own histories.
  Future<bool> _isFree(ChatKey chat) async =>
      await _memory.read.about(chat) == null &&
      (await ifReadable(_disk.read.about(chat)) == null ||
          _missedNames.any((missed) => missed.chat == chat));

  Future<void> _moveChat(ChatKey chat, ChatKey renamed) async {
    final target = renamed.target;
    if (await _onDisk(() => _disk.write.renameChat(chat, target)) == null) {
      await _bringToMemory(chat);
      await _copyNewest(chat);
      _missedNames.add((chat: chat, target: target));
      if (_missed.remove(chat.target) case final missed?) {
        _missed[target] = ChatWrites(
          renamed,
          isKept: false,
          gap: missed.gap,
          edits: missed.edits,
          confirmed: missed.confirmed,
          readMs: missed.readMs,
        );
      }
    }
    if (_inMemory.remove(chat.target)) {
      await _memory.write.renameChat(chat, target);
      _inMemory.add(target);
    }
  }

  /// The chats of another network are ours from now on.
  void takeHistory(NetworkKey from) => _change(() async {
    await _memory.write.moveHistory(from, _network);
    _missedOwner = from;
    await _tellMissed();
    return [
      for (final history in [_disk, _memory])
        for (final ChatSummary(:target)
            in await ifReadable(history.read.summaries(_network)) ??
                const <ChatSummary>[])
          _touched((network: _network, target: target)),
    ];
  });

  ChatKey _keyOf(String name) => (network: _network, target: _fold(name));

  CaseFolded _fold(String name) =>
      ObbyClient.fold(name, casemapping: casemapping);

  bool _isKept(String target) => rules.keepsHistory && _mayKeep(target);

  /// Where to add what happens in a chat now.
  _Part _liveIn(String name) {
    final chat = _keyOf(name);
    final isKept = _isKept(name);
    if (_steps.lastOrNull case _Parts(:final live)) {
      if (live[chat.target] case final part? when part.isKept == isKept) {
        _waiting++;
        return part;
      }
    }
    final part = _Part(chat, isKept: isKept);
    _addPart(part).live[chat.target] = part;
    return part;
  }

  _Parts _addPart(_Part part) {
    if (!rules.keepsHistory) _isComplete = false;
    if (_steps.lastOrNull is! _Parts) _steps.add(_Parts());
    _waiting += part.messages.length + 1;
    _saveSoon();
    return (_steps.last as _Parts)
      ..all.add(part)
      // What comes after this belongs behind it.
      ..live.remove(part.chat.target);
  }

  void _change(Future<List<ChatChanges>> Function() run) {
    _steps.add(_Change(run));
    _waiting++;
    _saveSoon();
  }

  void _changeBoth(
    ChatKey chat,
    Future<void> Function(HistoryWriter write) run, {
    bool isKept = true,
  }) => _change(() async {
    final isOnDisk =
        isKept &&
        await _onDisk(() async {
              await run(_disk.write);
              return true;
            }) !=
            null;
    if (!isOnDisk) await _bringToMemory(chat);
    if (_inMemory.contains(chat.target)) await run(_memory.write);
    return [_touched(chat)];
  });

  static ChatChanges _touched(ChatKey chat) =>
      (chat: chat, added: const [], edited: const []);

  void _saveSoon() => _saving ??= _saveAll();

  Future<void> _saveAll() async {
    // The rest of this input belongs in the same write.
    await null;
    while (_steps.isNotEmpty || (_hasMissed && _pause == null)) {
      final steps = _steps;
      _steps = [];
      _waiting = 0;
      await (_write = _saveSteps(steps));
    }
    _saving = null;
  }

  Future<void> _saveSteps(List<_Step> steps) async {
    await _tellMissed();
    for (final step in steps) {
      await _saveStep(step).onError<Object>(
        // What fails and never should takes none of the next steps along.
        (error, trace) => Zone.current.handleUncaughtError(error, trace),
      );
    }
  }

  Future<void> _saveStep(_Step step) async {
    final changes = await switch (step) {
      _Parts(:final all) => _saveParts(all),
      _Change(:final run) => run(),
    };
    _onSaved(changes, _diskResult);
    _diskResult = null;
  }

  /// The memory comes first, so what a reader copies from the disk meanwhile is
  /// known there.
  Future<List<ChatChanges>> _saveParts(List<_Part> parts) async {
    for (final part in parts) {
      if (part.needsMemory) await _bringToMemory(part.chat);
    }
    final inMemory = [
      for (final part in parts)
        if (_inMemory.contains(part.chat.target)) part,
    ];
    final changes = await _remember(inMemory);
    final forDisk = [for (final part in parts) part.forDisk];
    final onDisk = await _onDisk(
      () => _disk.write.apply(forDisk, applyEdit: _applyEdit),
      provesDisk: forDisk.any((writes) => writes.isKept),
    );
    if (onDisk == null) {
      forDisk.forEach(_miss);
      final others = [
        for (final part in parts)
          if (!inMemory.contains(part)) part,
      ];
      for (final part in others) {
        await _bringToMemory(part.chat);
      }
      return [...changes, ...await _remember(others)];
    }
    return [
      ...changes,
      for (final change in onDisk)
        if (!_inMemory.contains(change.chat.target))
          change
        // The memory has reported the rest.
        else if (change.edited.isNotEmpty)
          (chat: change.chat, added: const [], edited: change.edited),
    ];
  }

  Future<List<ChatChanges>> _remember(List<_Part> parts) => _memory.write.apply(
    [for (final part in parts) part.forMemory],
    applyEdit: _applyEdit,
  );

  /// Copies the newest messages. A reader copies older ones when it gets there.
  Future<void> _bringToMemory(ChatKey chat) async {
    if (!_inMemory.add(chat.target)) return;
    final about = await ifReadable(_disk.read.about(chat));
    final HistoryWindow(:messages) =
        await ifReadable(_disk.read.window(chat)) ?? HistoryWindow.nothing;
    await _memory.write.apply([
      for (final HistoryGap(:afterMs, :beforeMs, :isLost)
          in about?.gaps ?? const <HistoryGap>[]) ...[
        ChatWrites(chat, gap: (fromMs: afterMs, toMs: beforeMs)),
        if (isLost)
          ChatWrites(
            chat,
            page: (covered: (fromMs: afterMs, toMs: beforeMs), isEmpty: true),
          ),
      ],
      ChatWrites(
        chat,
        messages: [for (final row in messages) row.message],
        ids: [for (final row in messages) row.id],
        readMs: about?.readMs,
      ),
    ], applyEdit: _applyEdit);
    for (final PendingSend(:id, :timeMs, :command, :failure, :isPrivate)
        in await ifReadable(_disk.read.sends(chat)) ?? const <PendingSend>[]) {
      await _memory.write.addSend(
        chat,
        timeMs: timeMs,
        command: command as CommandSend,
        isPrivate: isPrivate,
      );
      if (failure != null) await _memory.write.failSend(id, failure);
    }
  }

  /// Copies much of what the disk has, since nobody finds it there by the new
  /// name. A stretch without a gap can be longer than this.
  Future<void> _copyNewest(ChatKey chat) async {
    final timeline = ChatTimeline.saved(
      disk: _disk,
      memory: _memory,
      chat: chat,
      casemapping: casemapping,
    );
    var edge = (await timeline.newest(limit: _mostCopied)).older;
    while (edge is MissingHere) {
      final place = ChatTimeline.pastGap(edge.gap);
      edge = (await timeline.before(place, limit: _mostCopied)).older;
    }
  }

  /// Writes to the disk once it knows what it missed. Returns null and starts a
  /// pause when it refuses.
  Future<T?> _onDisk<T extends Object>(
    Future<T> Function() write, {
    bool provesDisk = true,
  }) async {
    await _tellMissed();
    return _pause == null ? await _try(write, provesDisk: provesDisk) : null;
  }

  Future<T?> _try<T extends Object>(
    Future<T> Function() write, {
    bool provesDisk = true,
  }) async {
    try {
      final result = await write();
      if (provesDisk) _diskResult = SqlError.SQLITE_OK;
      return result;
    } on DriftRemoteException catch (error) {
      _diskResult = sqliteCodeOf(error);
      if (!_isClosed) _pause = Timer(_pauseAfterRefusal, _endPause);
      return null;
    }
  }

  void _endPause() {
    _pause?.cancel();
    _pause = null;
    if (_hasMissed) _saveSoon();
  }

  bool get _hasMissed =>
      _missedOwner != null || _missedNames.isNotEmpty || _missed.isNotEmpty;

  Future<void> _tellMissed() async {
    if (!_hasMissed || _pause != null) return;
    final isTold = await _try(() async {
      if (_missedOwner case final owner?) {
        await _disk.write.moveHistory(owner, _network);
        _missedOwner = null;
      }
      while (_missedNames.isNotEmpty) {
        final (:chat, :target) = _missedNames.first;
        await _disk.write.renameChat(chat, target);
        _missedNames.removeAt(0);
      }
      return await _disk.write.apply([
        ..._missed.values,
      ], applyEdit: _applyEdit);
    });
    if (isTold != null || _isClosed) {
      _missedOwner = null;
      _missedNames.clear();
      _missed.clear();
    }
    _onSaved(const [], _diskResult);
    _diskResult = null;
  }

  /// Of what the disk did not take we only keep where the hole is, and what was
  /// deleted, confirmed and read.
  void _miss(ChatWrites writes) {
    final ChatWrites(:chat, :gap, :edits, :confirmed) = writes;
    _isComplete = false;
    final before = _missed[chat.target];
    final times = [
      for (final message in writes.messages) message.key.timeMs,
      for (final (key: _, :message) in writes.replacements) message.key.timeMs,
    ];
    final spans = [
      ?before?.gap,
      ?gap,
      if (writes.page == null && times.isNotEmpty)
        (fromMs: times.min - 1, toMs: times.max + 1),
    ];
    _missed[chat.target] = ChatWrites(
      chat,
      isKept: false,
      gap: spans.isEmpty
          ? null
          : (
              fromMs: spans.map((span) => span.fromMs).min,
              toMs: spans.map((span) => span.toMs).max,
            ),
      edits: _newest([
        ...?before?.edits,
        ...edits.where((change) => isRedaction(change.edit)),
      ]),
      confirmed: _newest([...?before?.confirmed, ...confirmed]),
      readMs: writes.readMs ?? before?.readMs,
    );
  }

  static List<T> _newest<T>(List<T> all) =>
      all.sublist(max(0, all.length - _mostMissed));

  ChatMessage _applyEdit(ChatMessage message, MessageEdit edit) =>
      ObbyClient.edited(message, edit, casemapping: casemapping);

  /// The engine leaves out both ends of a stretch, the history includes them.
  static ServerPage _stretchOf(ObbyEventHistoryPage page) {
    final fromMs = page.afterMs + 1;
    return (
      covered: (fromMs: fromMs, toMs: max(fromMs, page.beforeMs - 1)),
      isEmpty: page.isEmpty,
    );
  }
}

typedef _Marking = ({HistoryStore store, MarkingRules rules, Mark mark});

sealed class _Step;

final class _Change extends _Step {
  new(this.run);

  final Future<List<ChatChanges>> Function() run;
}

/// What is saved together.
final class _Parts extends _Step {
  final List<_Part> all = [];

  /// The parts among them that take what happens now.
  final Map<CaseFolded, _Part> live = {};
}

/// What happened in one chat, all of it.
final class _Part {
  new(this.chat, {required this.isKept, this.gap, this.page});

  final ChatKey chat;

  /// Whether the disk may have it, except for encrypted messages.
  final bool isKept;
  final TimeSpan? gap;
  final ServerPage? page;
  final List<ChatMessage> messages = [];
  final List<Replacement> replacements = [];
  final List<ModelChangeMessageEdited> edits = [];
  final List<int> confirmed = [];
  int? readMs;

  bool get needsMemory => isKept
      ? messages.any((it) => it.encryption != null) ||
            replacements.any((it) => it.message.encryption != null)
      : messages.isNotEmpty ||
            replacements.isNotEmpty ||
            edits.isNotEmpty ||
            readMs != null;

  ChatWrites get forDisk => ChatWrites(
    chat,
    isKept: isKept,
    messages: [
      for (final message in messages)
        if (message.encryption == null) message,
    ],
    replacements: [
      for (final it in replacements)
        if (it.message.encryption == null) it,
    ],
    edits: edits,
    page: page,
    gap: gap,
    confirmed: confirmed,
    readMs: readMs,
  );

  ChatWrites get forMemory => ChatWrites(
    chat,
    messages: messages,
    replacements: replacements,
    edits: edits,
    page: page,
    gap: gap,
    confirmed: confirmed,
    readMs: readMs,
  );
}
