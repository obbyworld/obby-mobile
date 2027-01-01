import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:obby_mobile/engine/saying.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';

/// Why nothing comes before the oldest message.
enum HistoryStart {
  /// Nothing was said before it.
  beginning,

  /// The server has no more, or keeps no history at all.
  unavailable,

  /// We have no more, and cannot ask the server now.
  offline,
}

/// The loaded part of a chat. It is read from the disk first, and the server is
/// asked for what is missing there.
final class ChatHistory extends ChangeNotifier {
  new(this._session, this._chat, this.reader)
    : timeline = _session.timelineOf(_chat) {
    _changes = timeline.changes.listen((change) {
      _waiting.add(change);
      unawaited(_inOrder(_takeChanges));
    });
    _sent = _session.sent.listen((target) {
      if (_session.fold(target) == _session.fold(_chat)) {
        unawaited(reader.jumpToLatest());
      }
    });
    _session.state.addListener(_onState);
  }

  final Session _session;

  /// The channel or the person, as they are called now.
  final String _chat;
  final ChatTimeline timeline;

  /// What is near the reader has to stay loaded.
  final TimelineController reader;
  late final StreamSubscription<ChatChanges> _changes;
  late final StreamSubscription<String> _sent;

  static const _mostLoaded = 1000;
  static const _leftOnEachSide = 400;

  /// Oldest first. Something is missing between two of them.
  List<HistoryWindow> get windows => _windows;
  List<HistoryWindow> _windows = const [];

  /// Our messages that the server has not confirmed.
  List<PendingSend> get sends => isAtEnd ? _sends : const [];
  List<PendingSend> _sends = const [];

  /// Null while something older may come.
  HistoryStart? get start =>
      _start == .offline || _oldest?.older is NothingSaved ? _start : null;
  HistoryStart? _start;

  bool get isOpen => _windows.isNotEmpty;

  /// Whether the newest message of the chat is loaded.
  bool get isAtEnd => _windows.lastOrNull?.newer is NothingSaved;

  final List<ChatChanges> _waiting = [];
  Future<void> _reading = Future.value();
  bool _isDisposed = false;
  bool _wasConnected = false;

  bool get _isConnected => _session.state.value.phase == .registered;

  HistoryWindow? get _oldest => _windows.firstOrNull;

  /// Finds the messages around [place], or the newest, and returns what shows
  /// them. The reader may have moved on by then.
  Future<VoidCallback> find(MessagePlace? place) async {
    final (window, sends) = await _withSends(
      () => place == null ? timeline.newest() : timeline.around(place),
    );
    return () {
      _sends = sends;
      // What we miss after the newest comes by itself.
      _show([
        if (place == null) _join(window, HistoryWindow.nothing) else window,
      ]);
      // A message may have come between the read and now.
      unawaited(_inOrder(_readEnd));
    };
  }

  /// Where the message with this msgid is. The server may know one that we do
  /// not have.
  Future<MessagePlace?> locate(String msgid) async {
    final known = await timeline.placeOf(msgid);
    if (known != null) return known;
    final answer = await timeline.ask(
      HistoryRangeAround(at: HistoryPoint(msgid: msgid, timeMs: 0)),
    );
    return answer is ObbyEventHistoryPage
        ? await timeline.placeOf(msgid)
        : null;
  }

  /// Puts what comes before the oldest message above it, and returns false when
  /// the server does not answer.
  Future<bool> loadOlder() async {
    final oldest = _oldest;
    if (oldest == null) return true;
    if (oldest.older is NothingSaved) return await _askForOlder(oldest);
    if (await fill(oldest)) return true;
    if (oldest.older case MissingHere(:final gap)) {
      final past = await timeline.beforeGap(gap);
      if (_oldest != oldest) return true;
      if (past.messages.isEmpty) return _endOffline();
      _show([past, ..._windows]);
    }
    return true;
  }

  /// Gets some of what is missing before [window].
  Future<bool> fill(HistoryWindow window) async {
    final HistoryWindow(:older, :messages) = window;
    final first = messages.first;
    if (older is MissingHere) {
      final answer = await timeline.ask(
        HistoryRangeBefore(at: _pointOf(first)),
      );
      if (answer is! ObbyEventHistoryPage) return false;
    }
    await _inOrder(() => _readBefore(first));
    final now = _windows
        .where((window) => window.messages.firstOrNull?.id == first.id)
        .firstOrNull
        ?.older;
    // A server that sends the same page each time gets us nowhere.
    return older is! MissingHere || now is! MissingHere || now.gap != older.gap;
  }

  /// Puts what comes after the newest loaded message below it.
  Future<bool> loadNewer() async {
    final newest = _windows.lastOrNull;
    if (newest == null || newest.messages.isEmpty) return true;
    final last = newest.messages.last;
    if (newest.newer case MissingHere(:final gap)) {
      final answer = await timeline.ask(HistoryRangeAfter(at: _pointOf(last)));
      if (answer is! ObbyEventHistoryPage) {
        final past = await timeline.afterGap(gap);
        if (_windows.lastOrNull != newest) return true;
        if (past.messages.isEmpty) return false;
        _show([..._windows, past]);
        return true;
      }
    }
    await _inOrder(() => _readAfter(last));
    return true;
  }

  /// Sends a message that failed once more, at the end of the chat. A private
  /// one stays where it is when it would leave as plain text, unless the reader
  /// agreed to that with [mayBePlain].
  Future<void> sendAgain(PendingSend failed, {required bool mayBePlain}) async {
    // The encryption can end while we wait for the engine and the disk.
    final staysEncrypted =
        !mayBePlain && (failed.isPrivate || _session.showsEncrypted(_chat));
    if (!mayBePlain) {
      final waiting = _session.encryptionRequests.value;
      if (waiting.containsKey(_session.fold(_chat))) return;
      if (staysEncrypted && await _session.sendsPlain(_chat)) return;
    }
    final CommandSend(:text, :kind, :replyTo, :context, :tags, :file) =
        failed.command as CommandSend;
    await forgetSend(failed);
    _session.send(
      CommandSend(
        id: Session.newId(),
        target: _chat,
        text: text,
        kind: kind,
        replyTo: replyTo,
        context: context,
        tags: tags,
        file: file,
        encryptedOnly: staysEncrypted ? true : null,
      ),
    );
  }

  Future<void> forgetSend(PendingSend failed) async {
    await timeline.removeSend(failed.id);
    await _inOrder(_readSends);
  }

  /// A page can hold nothing we show and still not be the last one.
  Future<bool> _askForOlder(HistoryWindow oldest) async {
    final first = oldest.messages.firstOrNull;
    var from = first == null ? null : _pointOf(first);
    while (true) {
      final answer = await timeline.ask(
        from == null
            ? const HistoryRangeLatest()
            : HistoryRangeBefore(at: from),
      );
      if (_isDisposed || _oldest?.messages.firstOrNull?.id != first?.id) {
        return true;
      }
      switch (answer) {
        case ObbyEventHistoryPage(isEmpty: true):
          _end(.beginning);
          return true;
        case ObbyEventHistoryPage(:final afterMs, :final messages):
          await _inOrder(() => first == null ? _readEnd() : _readBefore(first));
          if (_oldest?.messages.firstOrNull?.id != first?.id) return true;
          final oldest = messages.firstOrNull;
          final reached = HistoryPoint(
            msgid: oldest?.msgid,
            timeMs: oldest?.key.timeMs ?? afterMs + 1,
          );
          if (from != null &&
              (reached.timeMs > from.timeMs || reached.msgid == from.msgid)) {
            _end(.unavailable);
            return true;
          }
          from = reached;
        case ObbyEventHistoryFailed(
          reason: SendFailureDisconnected() || SendFailureUnanswered(),
        ):
          return _endOffline();
        default:
          _end(.unavailable);
          return true;
      }
    }
  }

  void _end(HistoryStart start) {
    _start = start;
    if (!_isDisposed) notifyListeners();
  }

  /// Returns false when we are connected and the server did not answer.
  bool _endOffline() {
    if (_isConnected) return false;
    _end(.offline);
    return true;
  }

  /// A server can offer its history only after we logged in.
  void _onState() {
    if (_isConnected && !_wasConnected && _start != .beginning) {
      _start = null;
      notifyListeners();
    }
    _wasConnected = _isConnected;
  }

  static HistoryPoint _pointOf(SavedMessage saved) => HistoryPoint(
    msgid: saved.message.msgid,
    timeMs: saved.message.key.timeMs,
  );

  // Reading, one step at a time

  Future<void> _inOrder(Future<void> Function() read) =>
      _reading = _reading.then((_) async {
        if (!_isDisposed) await read();
      });

  Future<void> _readBefore(SavedMessage message) async {
    var first = message;
    while (true) {
      final more = await timeline.before(first.place);
      final at = _windows.indexWhere(
        (window) => window.messages.firstOrNull?.id == first.id,
      );
      if (at < 0) return;
      final above = at == 0 ? null : _windows[at - 1];
      final (known, added) = _splitAt(above?.messages.last.place, more);
      final isJoined = above != null && known > 0;
      final window = _join(added, _windows[at]);
      _show([
        ..._windows.take(isJoined ? at - 1 : at),
        if (isJoined) _join(above, window) else window,
        ..._windows.skip(at + 1),
      ]);
      if (above == null || isJoined || more.older is! MoreSaved) return;
      first = window.messages.first;
    }
  }

  /// How many of these messages are not after [last], and the others.
  static (int known, HistoryWindow added) _splitAt(
    MessagePlace? last,
    HistoryWindow more,
  ) {
    final HistoryWindow(:messages, :older, :newer, :lost) = more;
    if (last == null) return (0, more);
    final known = messages.where((it) => !_isAfter(it.place, last)).length;
    return (
      known,
      HistoryWindow(
        messages: messages.sublist(known),
        older: older,
        newer: newer,
        lost: lost,
      ),
    );
  }

  static HistoryWindow _join(HistoryWindow above, HistoryWindow below) =>
      HistoryWindow(
        messages: [...above.messages, ...below.messages],
        older: above.older,
        newer: below.newer,
        lost: {...above.lost, ...below.lost}.toList(),
      );

  Future<void> _readAfter(SavedMessage last) async {
    final more = await timeline.after(last.place);
    if (_windows.lastOrNull?.messages.lastOrNull?.id != last.id) return;
    _show([..._windows.take(_windows.length - 1), _join(_windows.last, more)]);
  }

  Future<void> _takeChanges() async {
    if (_waiting.isEmpty) return;
    final changes = _waiting.toList();
    _waiting.clear();
    final edited = {
      for (final change in changes)
        for (final saved in change.edited) saved.id: saved,
    };
    final added = [for (final change in changes) ...change.added];
    _windows = [for (final window in _windows) _changed(window, edited, added)];
    await _readEnd();
  }

  static HistoryWindow _changed(
    HistoryWindow window,
    Map<int, SavedMessage> edited,
    List<SavedMessage> added,
  ) {
    final HistoryWindow(:messages, :older, :newer, :lost) = window;
    if (messages.isEmpty) return window;
    final late = [
      for (final saved in added)
        if (_isAfter(saved.place, messages.first.place) &&
            _isAfter(messages.last.place, saved.place))
          saved,
    ];
    if (late.isEmpty && !messages.any((it) => edited.containsKey(it.id))) {
      return window;
    }
    final known = {for (final saved in messages) saved.id};
    return HistoryWindow(
      messages: [
        for (final saved in messages) edited[saved.id] ?? saved,
        for (final saved in late)
          if (!known.contains(saved.id)) saved,
      ]..sort((a, b) => _isAfter(a.place, b.place) ? 1 : -1),
      older: older,
      newer: newer,
      lost: lost,
    );
  }

  Future<void> _readSends() async {
    _sends = await timeline.sends();
    if (!_isDisposed) notifyListeners();
  }

  /// A message of ours is saved in the moment it stops to wait, so we read
  /// again when that happened in between.
  Future<(T, List<PendingSend>)> _withSends<T>(
    Future<T> Function() read,
  ) async {
    var sends = await timeline.sends();
    while (true) {
      final result = await read();
      final now = await timeline.sends();
      if (listEquals(
        [for (final send in sends) send.id],
        [for (final send in now) send.id],
      )) {
        return (result, now);
      }
      sends = now;
    }
  }

  /// Follows the end of the chat while the newest message is loaded.
  Future<void> _readEnd() async {
    var isBehind = isAtEnd;
    if (!isBehind) _sends = await timeline.sends();
    while (isBehind) {
      final last = _windows.last.messages.lastOrNull;
      final (more, sends) = await _withSends(
        () => last == null ? timeline.newest() : timeline.after(last.place),
      );
      // We missed something, and the reader first wants what is new.
      final present = more.newer is MissingHere
          ? await timeline.newest()
          : HistoryWindow.nothing;
      if (_windows.lastOrNull?.messages.lastOrNull?.id != last?.id) break;
      final window = _join(_windows.last, more);
      final isPresentNew =
          present.messages.isNotEmpty &&
          _isAfter(present.messages.first.place, window.messages.last.place);
      isBehind =
          more.newer is MoreSaved && reader.intent == TimelineIntent.following;
      _sends = sends;
      final staysAtEnd = isBehind || more.newer is MissingHere && !isPresentNew;
      _show([
        ..._windows.take(_windows.length - 1),
        if (staysAtEnd) _join(window, HistoryWindow.nothing) else window,
        if (isPresentNew) present,
      ]);
    }
    if (!_isDisposed) notifyListeners();
  }

  void _show(List<HistoryWindow> windows) {
    if (_isDisposed) return;
    _windows = _nearReader(windows);
    notifyListeners();
  }

  /// Drops what is far from the reader once there is much.
  List<HistoryWindow> _nearReader(List<HistoryWindow> windows) {
    final ids = [
      for (final window in windows)
        for (final saved in window.messages) saved.id,
    ];
    if (ids.length <= _mostLoaded) return windows;
    final place = reader.intent == TimelineIntent.following
        ? ids.length
        : ids.indexOf(switch (reader.visible?.first) {
            final int id => id,
            _ => -1,
          });
    if (place < 0) return windows;
    var passed = 0;
    final near = <HistoryWindow>[];
    for (final window in windows) {
      final HistoryWindow(:messages, :older, :newer, :lost) = window;
      final from = max(0, place - _leftOnEachSide - passed);
      final to = min(messages.length, place + _leftOnEachSide - passed);
      passed += messages.length;
      if (from >= to) continue;
      near.add(
        HistoryWindow(
          messages: messages.sublist(from, to),
          older: from == 0 ? older : const MoreSaved(),
          newer: to == messages.length ? newer : const MoreSaved(),
          lost: lost,
        ),
      );
    }
    return near;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _session.state.removeListener(_onState);
    unawaited(_changes.cancel());
    unawaited(_sent.cancel());
    super.dispose();
  }
}

bool _isAfter(MessagePlace a, MessagePlace b) =>
    a.timeMs == b.timeMs ? a.id > b.id : a.timeMs > b.timeMs;
