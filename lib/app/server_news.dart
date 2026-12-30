import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/chat_timeline.dart' show ifReadable;
import 'package:obby_mobile/engine/live_value.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';

/// What waits for the reader on one server.
final class ServerNews {
  new(this._session, this._values, HistoryReader history)
    : _saved = LiveValue(
        const [],
        () => ifReadable(history.summaries(_session.keyOf('').network)),
      ) {
    _saved
      ..markStale()
      ..addListener(_count);
    _session.targets.addListener(_count);
    _saves = _session.changes.listen((_) => _saved.markStale());
    _events = _session.events.listen((events) => events.forEach(_onEvent));
  }

  final Session _session;
  final ValueStore _values;
  final LiveValue<List<ChatSummary>> _saved;
  late final StreamSubscription<void> _saves;
  late final StreamSubscription<void> _events;

  /// Every chat with something unread.
  ValueListenable<Map<CaseFolded, Unread>> get unread => _unread;
  final _unread = ValueNotifier<Map<CaseFolded, Unread>>(const {});

  /// What the chats that are not muted have together.
  ValueListenable<Unread> get total => _total;
  final _total = ValueNotifier<Unread>((unread: 0, mentions: 0));
  final Set<ValueNotifier<bool>> _mutes = {};

  /// The invites to us that wait for an answer, one for each channel.
  ValueListenable<List<ObbyEventInvited>> get invites => _invites;
  final _invites = ValueNotifier<List<ObbyEventInvited>>(const []);
  static const _mostInvites = 5;

  void dismiss(ObbyEventInvited invite) => _removeInvites(invite.channel);

  void dispose() {
    unawaited(_saves.cancel());
    unawaited(_events.cancel());
    _session.targets.removeListener(_count);
    for (final isMuted in _mutes) {
      isMuted.removeListener(_addUp);
    }
    _saved.dispose();
    _total.dispose();
    _unread.dispose();
    _invites.dispose();
  }

  void _count() {
    final saved = {for (final chat in _saved.value) chat.target: chat};
    final unread = <CaseFolded, Unread>{};
    for (final target in _session.targets.value) {
      final id = _session.fold(target.name);
      final count = unreadOf(target, saved[id]);
      if (count.unread > 0 || count.mentions > 0) unread[id] = count;
    }
    if (mapEquals(unread, _unread.value)) return;
    _unread.value = unread;
    _addUp();
  }

  void _addUp() {
    var unread = 0;
    var mentions = 0;
    for (final MapEntry(key: chat, value: count) in _unread.value.entries) {
      final isMuted = _values.of(
        Setting.muted,
        server: _session.server,
        chat: chat,
      );
      if (_mutes.add(isMuted)) isMuted.addListener(_addUp);
      if (isMuted.value) continue;
      unread += count.unread;
      mentions += count.mentions;
    }
    _total.value = (unread: unread, mentions: mentions);
  }

  void _onEvent(ObbyEvent event) {
    if (event case ObbyEventInvited(:final channel, :final nick)
        when _session.fold(nick) ==
            _session.fold(_session.state.value.me.nick)) {
      _removeInvites(channel);
      _invites.value = [event, ..._invites.value.take(_mostInvites - 1)];
    } else if (event case ObbyEventModelChanged(
      change: ModelChangeChannelJoined(:final channel),
    )) {
      _removeInvites(channel);
    } else if (event case ObbyEventIsupportToken(
      token: 'NETWORK',
      :final value?,
    )) {
      final name = _values.of(Setting.serverName, server: _session.server);
      if (name.value.isEmpty) name.value = value;
    }
  }

  void _removeInvites(String channel) {
    final id = _session.fold(channel);
    if (!_invites.value.any((it) => _session.fold(it.channel) == id)) return;
    _invites.value = [
      for (final invite in _invites.value)
        if (_session.fold(invite.channel) != id) invite,
    ];
  }
}

/// The engine counts among the messages it holds, and the history among all of
/// them. A history that is behind with the read position does not count.
Unread unreadOf(TargetSummary target, ChatSummary? saved) {
  final readMs = switch (target.readMarker) {
    ReadMarkerAt(:final timeMs) => timeMs,
    ReadMarkerNeverRead() || ReadMarkerNotTold() => 0,
  };
  return saved == null || (saved.readMs ?? 0) < readMs
      ? (unread: target.unread, mentions: target.mentions)
      : (
          unread: max(target.unread, saved.unread),
          mentions: max(target.mentions, saved.mentions),
        );
}
