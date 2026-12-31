import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/bouncer_networks.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/chat_timeline.dart' show ifReadable;
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/live_value.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/channel_directory.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/chat/server_notice.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/server_media.dart';

/// What waits for the reader on one server.
final class ServerNews {
  new(
    this._session,
    this._values,

    /// The one on the disk comes first.
    this._histories,
    Gate gate, {
    required this._player,
    required this.networks,
  }) : media = ServerMedia(_values, gate, _session.server) {
    _saved
      ..markStale()
      ..addListener(_count);
    _session.targets.addListener(_count);
    _session.encryptionRequests.addListener(_count);
    _ignoreList.addListener(_count);
    _highlights.addListener(_count);
    _session.state.addListener(_keepPicture);
    _session.problem.addListener(_onProblem);
    _saves = _session.changes.listen((_) => _saved.markStale());
    _events = _session.events.listen((events) => events.forEach(_onEvent));
  }

  final Session _session;
  final ValueStore _values;
  final List<HistoryReader> _histories;
  late final ValueNotifier<List<String>> _ignoreList = _values.of(
    Setting.ignoreList,
  );
  late final ValueNotifier<bool> _highlights = _values.of(
    Setting.highlightMentions,
  );
  late final LiveValue<List<ChatSummary>> _saved = LiveValue(
    const [],
    () async {
      final network = _network = _session.keyOf('').network;
      final all = [
        for (final history in _histories)
          await ifReadable(history.summaries(network)) ?? const <ChatSummary>[],
      ];
      return _merged(all);
    },
  );

  /// Whose chats we count. Another address or account has others.
  NetworkKey? _network;
  late final StreamSubscription<void> _saves;
  late final StreamSubscription<void> _events;

  final MediaPlayer _player;

  /// What its chats may load.
  final ServerMedia media;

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

  /// The channels that did not let us in, and why.
  ValueListenable<Map<CaseFolded, PartedRefused>> get refusals => _refusals;
  final _refusals = ValueNotifier<Map<CaseFolded, PartedRefused>>(const {});

  late final channels = ChannelDirectory(_session);

  /// What a bouncer brings us to. Other servers have none.
  final BouncerNetworks networks;

  /// The private chats the reader closed, with nothing new since, those with
  /// ignored people, and the old names of people who are here under a new one.
  ValueListenable<Set<CaseFolded>> get closed => _closed;
  final _closed = ValueNotifier<Set<CaseFolded>>(const {});
  final Set<ValueNotifier<int>> _closings = {};

  /// Until somebody writes again, or the reader opens the chat.
  void closeChat(TargetSummary target) {
    final id = _session.fold(target.name);
    if (_session.encryptionRequests.value[id]?.isRefused ?? false) {
      _session.giveUpEncrypting(target.name);
    }
    // The clock of the server decides what comes later.
    _closingOf(id).value = max(1, _newestMs(target, _savedOf(id)));
  }

  /// The problem the reader does not want to hear of until it is over.
  final hiddenProblem = ValueNotifier<LinkProblem?>(null);

  /// A nick the server said has an account.
  ValueListenable<String> get registeredNick => _registeredNick;
  final _registeredNick = ValueNotifier<String>('');

  void _onProblem() {
    if (_session.problem.value == null) hiddenProblem.value = null;
  }

  /// What the server said to us alone, the oldest first.
  ValueListenable<List<ServerNotice>> get notices => _notices;
  final _notices = ValueNotifier<List<ServerNotice>>(const []);
  static const _mostNotices = 200;
  int _lastNotice = 0;

  /// The message of the day ends it, or that there is none.
  bool _isGreeting = true;

  /// What of [notices] the reader has not seen, and should hear of.
  ValueListenable<({bool isNew, bool hasProblem})> get unseen => _unseen;
  final _unseen = ValueNotifier<({bool isNew, bool hasProblem})>((
    isNew: false,
    hasProblem: false,
  ));

  void markNoticesSeen() => _unseen.value = (isNew: false, hasProblem: false);

  void _stopDeleted(String chat, String msgid) =>
      _player.leave(_session.server, chat: _session.fold(chat), msgid: msgid);

  void dismiss(ObbyEventInvited invite) => _removeInvites(invite.channel);

  void dispose() {
    _player.leave(_session.server);
    unawaited(_saves.cancel());
    unawaited(_events.cancel());
    _session.targets.removeListener(_count);
    _session.encryptionRequests.removeListener(_count);
    _ignoreList.removeListener(_count);
    _highlights.removeListener(_count);
    _session.state.removeListener(_keepPicture);
    _session.problem.removeListener(_onProblem);
    for (final isMuted in _mutes) {
      isMuted.removeListener(_addUp);
    }
    for (final closing in _closings) {
      closing.removeListener(_count);
    }
    media.dispose();
    _saved.dispose();
    _total.dispose();
    _unread.dispose();
    _invites.dispose();
    _notices.dispose();
    _unseen.dispose();
    _refusals.dispose();
    channels.dispose();
    networks.dispose();
    _closed.dispose();
    hiddenProblem.dispose();
    _registeredNick.dispose();
  }

  /// The next start shows it before we are connected.
  void _keepPicture() {
    final ClientState(:phase, :isupport, :services) = _session.state.value;
    if (phase != ConnectionPhase.registered || isupport.isEmpty) return;
    _values.of(Setting.icon, server: _session.server).value =
        isupport['draft/ICON'] ?? isupport['ICON'] ?? '';
    _values.of(Setting.fileHosts, server: _session.server).value = [
      ?services.fileHost,
      ...services.openFileHosts,
    ];
    _tellMedia();
  }

  void _tellMedia() => media
    ..usePacks(
      network: _session.state.value.isupport['draft/EMOJI'],
      chats: {
        for (final TargetSummary(:name, :channelMetadata)
            in _session.targets.value)
          _session.fold(name): ?channelMetadata['draft/emoji'],
      },
    )
    ..encrypted = {
      for (final TargetSummary(:name, :encryption) in _session.targets.value)
        if (encryption is! EncryptionStateNone) _session.fold(name),
    };

  void _count() {
    if (_network != _session.keyOf('').network) _saved.markStale();
    _tellMedia();
    final saved = {for (final chat in _saved.value) chat.target: chat};
    final unread = <CaseFolded, Unread>{};
    final closed = <CaseFolded>{};
    for (final target in _session.targets.value) {
      final id = _session.fold(target.name);
      final isClosed = _isClosed(target, id, saved[id]);
      if (isClosed) unawaited(_forget(target.name));
      final isOldName = target.renamedTo != null && target.newest == null;
      if (isClosed ||
          isOldName ||
          !target.isChannel && _session.ignores(target.name)) {
        closed.add(id);
        continue;
      }
      final count = _unreadIn(target, saved[id]);
      if (count.unread > 0 || count.mentions > 0) unread[id] = count;
    }
    if (!setEquals(closed, _closed.value)) _closed.value = closed;
    if (mapEquals(unread, _unread.value)) return;
    _unread.value = unread;
    _addUp();
  }

  /// Encryption can have begun since the last frame, and it would go with the
  /// chat.
  Future<void> _forget(String nick) async {
    final target = await _session.readTarget(nick);
    if (target == null) return;
    final id = _session.fold(nick);
    if (!_isClosed(target, id, _savedOf(id))) return;
    _session.send(CommandForgetConversation(nick: nick, newest: target.newest));
  }

  /// A closed chat that is encrypted, or about to be, opens again.
  bool _isClosed(TargetSummary target, CaseFolded id, ChatSummary? saved) {
    if (target.isChannel) return false;
    final closing = _closingOf(id);
    if (closing.value == 0) return false;
    if (target.encryption is EncryptionStateNone &&
        !_session.encryptionRequests.value.containsKey(id) &&
        _newestMs(target, saved) <= closing.value) {
      return true;
    }
    closing.value = 0;
    return false;
  }

  ValueNotifier<int> _closingOf(CaseFolded id) {
    final closing = _values.of(
      Setting.closedAtMs,
      server: _session.server,
      chat: id,
    );
    if (_closings.add(closing)) closing.addListener(_count);
    return closing;
  }

  ChatSummary? _savedOf(CaseFolded id) =>
      _saved.value.where((chat) => chat.target == id).firstOrNull;

  static int _newestMs(TargetSummary target, ChatSummary? saved) =>
      max(target.newest?.timeMs ?? 0, saved?.newestMs ?? 0);

  /// The history counts, since the engine holds only the newest messages.
  Unread _unreadIn(TargetSummary target, ChatSummary? saved) {
    final isRead = switch (target.readMarker) {
      ReadMarkerAt(:final timeMs) => (saved?.newestMs ?? 0) <= timeMs,
      ReadMarkerNeverRead() || ReadMarkerNotTold() => false,
    };
    // In a channel all of the history counts until we know where we are.
    final isUnknown = target.isChannel && saved?.readMs == null;
    return saved == null || isRead || isUnknown
        ? (unread: 0, mentions: 0)
        : (
            unread: saved.unread,
            mentions: _highlights.value ? saved.mentions : saved.replies,
          );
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
    if (event is ObbyEventRegistered) _isGreeting = true;
    final isShown = event is ObbyEventChannelListFailed && channels.isShown;
    if (noticeOf(event, isGreeting: _isGreeting) case final notice?
        when !isShown) {
      _addNotice(notice);
    }
    if (event is ObbyEventMessageOfTheDay) _isGreeting = false;
    if (event case ObbyEventInvited(:final channel, :final nick)
        when _session.fold(nick) ==
                _session.fold(_session.state.value.me.nick) &&
            !_isIgnored(event)) {
      _invites.value = [
        event,
        ..._invites.value
            .where((it) => !_isTo(it, channel))
            .take(_mostInvites - 1),
      ];
    } else if (event case ObbyEventModelChanged(
      change: ModelChangeChannelJoined(:final channel),
    )) {
      _removeInvites(channel);
      _setRefusal(channel, null);
    } else if (event case ObbyEventModelChanged(
      change: ModelChangeChannelParted(:final channel, :final why),
    )) {
      _setRefusal(channel, why is PartedRefused ? why : null);
    } else if (event case ObbyEventModelChanged(
      change: ModelChangeMessageEdited(
        :final target,
        :final msgid,
        edit: MessageEditRedact(),
      ),
    )) {
      _stopDeleted(target, msgid);
    } else if (event case ObbyEventModelChanged(
      change: ModelChangeConversationForgotten(:final nick),
    )) {
      unawaited(_dropClosed(_session.fold(nick)));
    } else if (event case ObbyEventHistoryPage(:final target, :final edits)) {
      for (final HistoryEdit(:msgid, :edit) in edits) {
        if (edit is MessageEditRedact) _stopDeleted(target, msgid);
      }
    } else if (event case ObbyEventIsupportToken(
      token: 'NETWORK',
      :final value?,
    )) {
      final name = _values.of(Setting.serverName, server: _session.server);
      if (name.value.isEmpty) name.value = value;
    } else if (event
        case ObbyEventServerReply(
              command: 'NICK',
              code: 'REGISTERED',
              context: [final nick, ...],
            ) ||
            ObbyEventServerReply(
              command: 'REGISTER',
              code: 'ACCOUNT_EXISTS',
              context: [final nick, ...],
            )) {
      _registeredNick.value = nick;
    } else if (event case ObbyEventAccount(:final update)) {
      final unverified = _values.of(
        Setting.unverifiedAccount,
        server: _session.server,
      );
      switch (update) {
        case AccountUpdateVerificationRequired(:final account):
          unverified.value = account;
        case AccountUpdateRegistered() || AccountUpdateVerified():
          unverified.value = '';
        case AccountUpdateRecoveryCodeSent() ||
            AccountUpdateRecoveryVerified() ||
            AccountUpdatePasswordChanged():
      }
    }
  }

  Future<void> _dropClosed(CaseFolded chat) async {
    // The view of the chat saves the draft when it goes.
    await WidgetsBinding.instance.endOfFrame;
    if (_closingOf(chat).value == 0) return;
    await _session.forgetClosedChat(chat);
  }

  bool _isIgnored(ObbyEventInvited invite) => _session.isIgnored(
    invite.by,
    username: invite.username,
    host: invite.host,
  );

  void _addNotice(NoticeText notice) {
    final (:kind, :text) = notice;
    if (kind == .welcome && !_values.of(Setting.showMotd).value) return;
    final isEnabled = _values.of(Setting.isEnabled, server: _session.server);
    // A server also ends the connection with an error when we ask it to.
    if (kind == .problem && !isEnabled.value) return;

    final known = _notices.value;
    final now = DateTime.now();
    final goesOn = switch (known.lastOrNull) {
      // Nothing tells where a long text ends, so what comes at once is one.
      ServerNotice(kind: final before, :final time)
          when kind == before && kind != .problem =>
        now.difference(time) < const Duration(seconds: 1),
      _ => false,
    };
    if (goesOn) {
      _notices.value = [
        ...known.take(known.length - 1),
        known.last.withLine(text),
      ];
      return;
    }
    // What a server says while we connect is the same each time, and a login
    // that fails has a strip of its own.
    if (!_isGreeting && _session.state.value.phase == .registered) {
      _unseen.value = (
        isNew: true,
        hasProblem: _unseen.value.hasProblem || kind == .problem,
      );
    }
    final kept = [
      for (final notice in known)
        if (kind != .welcome || notice.kind != .welcome) notice,
    ];
    _notices.value = [
      ...kept.skip(max(0, kept.length + 1 - _mostNotices)),
      ServerNotice(id: ++_lastNotice, time: now, text: text, kind: kind),
    ];
  }

  void _setRefusal(String channel, PartedRefused? why) {
    final id = _session.fold(channel);
    if (why == null && !_refusals.value.containsKey(id)) return;
    _refusals.value = {
      for (final MapEntry(:key, :value) in _refusals.value.entries)
        if (key != id) key: value,
      id: ?why,
    };
  }

  bool _isTo(ObbyEventInvited invite, String channel) =>
      _session.fold(invite.channel) == _session.fold(channel);

  void _removeInvites(String channel) {
    if (!_invites.value.any((it) => _isTo(it, channel))) return;
    _invites.value = [
      for (final invite in _invites.value)
        if (!_isTo(invite, channel)) invite,
    ];
  }
}

/// A chat that may not reach the disk is in the memory, and what is in both has
/// its newest messages there.
List<ChatSummary> _merged(List<List<ChatSummary>> histories) {
  final all = <String, ChatSummary>{};
  for (final chats in histories) {
    for (final chat in chats) {
      final ChatSummary(
        :target,
        :readMs,
        :newestMs,
        :unread,
        :mentions,
        :replies,
      ) = chat;
      final other = all[target];
      all[target] = other == null
          ? chat
          : ChatSummary(
              target: target,
              readMs: [?readMs, ?other.readMs].maxOrNull,
              newestMs: [?newestMs, ?other.newestMs].maxOrNull,
              unread: max(unread, other.unread),
              mentions: max(mentions, other.mentions),
              replies: max(replies, other.replies),
            );
    }
  }
  return all.values.toList();
}
