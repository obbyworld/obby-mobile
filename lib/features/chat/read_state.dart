import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:obby_mobile/engine/session.dart';

/// How far the reader has read one chat: where the "New" line stands, and when
/// the server hears about it.
final class ReadState extends ChangeNotifier {
  new(this._session, this._chat, this._timeline) {
    _changes = _timeline.changes.listen(_onChange);
  }

  static const _marksAfter = Duration(seconds: 1);

  /// Another device may have read further, and the server tells us soon.
  static const _waitsForMarker = Duration(seconds: 3);
  static const _lineStays = Duration(seconds: 4);

  final Session _session;
  final String _chat;
  final ChatTimeline _timeline;
  late final StreamSubscription<ChatChanges> _changes;
  Timer? _mark;
  Timer? _lineEnds;

  /// A chat that opens shows its end until we know better.
  bool _isWatched = true;
  int? _newestMs;
  int _asked = 0;
  bool _isDisposed = false;

  /// The message under the "New" line.
  MessagePlace? get firstUnread => _firstUnread;
  MessagePlace? _firstUnread;

  /// Whether messages that were said while we were away came to the end of the
  /// chat. The reader has not seen them come.
  bool get hasMissed => _hasMissed;
  bool _hasMissed = false;

  /// Tells whether the chat is in front of the reader, whether they are at its
  /// end, and when the newest message there was said.
  void update({
    required bool isLooking,
    required bool isAtEnd,
    required int? newestMs,
  }) {
    final isMarking = _mark?.isActive ?? false;
    if (!isLooking && isMarking) _markRead();
    if (!isAtEnd) {
      _mark?.cancel();
      _hasMissed = false;
    }
    _newestMs = newestMs;
    _isWatched = isLooking && isAtEnd;
    if (!_isWatched) return;
    if (_isNew(newestMs) && !isMarking) {
      _mark = Timer(_mayHearMore ? _waitsForMarker : _marksAfter, _markRead);
    }
    if (_firstUnread != null) _lineEnds ??= Timer(_lineStays, _endLine);
  }

  /// The reader goes back to the "New" line, so the end was not read yet.
  void takeBack() {
    _mark?.cancel();
    _lineEnds?.cancel();
    _lineEnds = null;
    _isWatched = _hasMissed = false;
  }

  Future<void> refresh() async {
    final asked = ++_asked;
    final unread = await _timeline.firstUnread();
    if (_isDisposed || asked != _asked) return;
    final place = _startsNow ? null : unread;
    if (place == null) _hasMissed = false;
    if (place == _firstUnread) return;
    _firstUnread = place;
    notifyListeners();
  }

  void _onChange(ChatChanges change) {
    final hasMissed = change.added.any(
      (saved) => saved.message.historical && !saved.message.own,
    );
    if (hasMissed && _isWatched) _hasMissed = true;
    if (hasMissed || (!_isWatched && _lineEnds == null)) unawaited(refresh());
  }

  void _endLine() {
    _lineEnds = null;
    unawaited(refresh());
  }

  TargetSummary? get _target => _session.targets.value
      .where((it) => _session.fold(it.name) == _session.fold(_chat))
      .firstOrNull;

  ReadMarker get _marker => _target?.readMarker ?? const ReadMarkerNotTold();

  /// What was said in a channel before we first read it is not new to us.
  bool get _startsNow =>
      _marker is ReadMarkerNeverRead && (_target?.isChannel ?? false);

  bool get _mayHearMore {
    final ClientState(:caps, :me) = _session.state.value;
    return _marker is ReadMarkerNotTold &&
        me.account != null &&
        caps.any((it) => it.name == 'draft/read-marker');
  }

  bool _isNew(int? timeMs) =>
      timeMs != null &&
      switch (_marker) {
        ReadMarkerAt(timeMs: final readMs) => timeMs > readMs,
        ReadMarkerNeverRead() || ReadMarkerNotTold() => true,
      };

  void _markRead() {
    _mark?.cancel();
    if (_newestMs case final newestMs?) {
      _hasMissed = false;
      _session.send(CommandMarkRead(target: _chat, atMs: newestMs));
    }
  }

  @override
  void dispose() {
    if (_mark?.isActive ?? false) _markRead();
    _isDisposed = true;
    _lineEnds?.cancel();
    unawaited(_changes.cancel());
    super.dispose();
  }
}
