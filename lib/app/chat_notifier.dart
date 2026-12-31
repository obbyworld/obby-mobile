import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/phone_language.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/db/history_search.dart' show SearchHit;
import 'package:obby_mobile/data/in_order.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/slashes.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/engine/chat_timeline.dart' show ifReadable;
import 'package:obby_mobile/engine/saying.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/without_window.dart';
import 'package:obby_mobile/features/chat/composer/typed_command.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';

/// Whether the reader has this chat in front of them.
typedef IsLookingAt = bool Function(Session session, CaseFolded chat);

/// What a notification says, and why the last answer did not go out.
typedef NotifiedText = ({
  /// Null when an earlier run showed it, and then we know no more of it.
  List<NotifiedMessage>? messages,
  NotifiedMessage? answer,
  String? note,

  /// The time of the last message.
  int shownMs,

  /// Whether it has a message that never reaches the disk.
  bool wasEncrypted,
  bool isStranger,
});

/// The notifications of all servers, for as long as the process lives.
final class ShownNotifications {
  /// Those of this run. The one with the oldest news comes first.
  final Map<NotifiedChat, NotifiedText> shown = {};
  DateTime? soundedAt;

  /// The time of the message that made the last sound in a chat.
  final Map<NotifiedChat, int> soundedMs = {};
}

/// Shows what waits in each chat of one server as a notification of the phone.
///
/// It comes from the history, by the same marks that count what is unread. So
/// it goes by itself once the chat is read on any device, muted or deleted.
final class ChatNotifier {
  new(
    this._session,
    this._values,
    this._drafts,
    this._histories,
    this._notified, {
    required this._isLookingAt,
    this._now = DateTime.now,
  }) {
    _changes = _session.changes.listen(_onChange);
    _settings.addListener(_checkShown);
    _session.departures.addListener(_checkShown);
    _account.addListener(_onAccount);
    _events = _session.events.listen(_onEvents);
    _checks = inOrder(_checks, _findShown);
  }

  final Session _session;
  final ValueStore _values;
  final Drafts _drafts;
  final List<HistoryReader> _histories;
  final IsLookingAt _isLookingAt;
  final DateTime Function() _now;
  late final StreamSubscription<void> _changes;
  late final StreamSubscription<void> _events;
  late final ValueNotifier<String> _account = _values.of(
    Setting.account,
    server: _server,
  );
  late final Listenable _settings = Listenable.merge([
    _values.of(Setting.showNotifications),
    _values.of(Setting.highlightMentions),
  ]);

  final ShownNotifications _notified;
  late final Map<NotifiedChat, NotifiedText> _shown = _notified.shown;
  final Set<ValueNotifier<bool>> _mutes = {};

  /// The chats to look at again, and what just came there.
  final Map<CaseFolded, Set<int>> _waiting = {};

  /// The system can run a press again while the first run still waits.
  final Map<String, Future<void>> _answers = {};
  Future<void> _checks = Future.value();
  bool _isDisposed = false;

  static const _mostChats = 20;
  static const _mostShown = 8;
  static const _longestText = 1000;
  static const _quietMs = 5000;
  static const _quietForAll = Duration(seconds: 2);
  static const _mostSavedAnswers = 50;

  /// The nick can be somebody else's by then.
  static const _longestWait = Duration(minutes: 2);

  String get _server => _session.server;

  NotifiedChat _about(CaseFolded chat) => (server: _server, chat: chat);

  Iterable<CaseFolded> get _shownHere => [
    for (final (:server, :chat) in _shown.keys)
      if (server == _server) chat,
  ];

  Future<void> _findShown() async {
    final left = await shownNotifications();
    for (final MapEntry(key: about, value: (:shownMs, :wasEncrypted))
        in left.entries) {
      if (about.server != _server || _shown.containsKey(about)) continue;
      final isStranger = await _isStranger(about.chat);
      _shown[about] = (
        messages: null,
        answer: null,
        note: null,
        shownMs: shownMs,
        wasEncrypted: wasEncrypted,
        isStranger: isStranger,
      );
    }
    _checkShown();
  }

  /// Ends when all that was saved until now is shown.
  Future<void> get isUpToDate async {
    Future<void> last;
    do {
      await (last = _checks);
    } while (!identical(last, _checks));
  }

  void _checkShown() => _shownHere.forEach(_check);

  void _onChange(ChatChanges change) {
    final (chat: (network: _, target: chat), :added, edited: _) = change;
    if (chat.isEmpty) return _checkShown();
    final news = {
      for (final SavedMessage(:id, :message) in added)
        if (!message.historical && !message.own) id,
    };
    if (news.isNotEmpty || _shown.containsKey(_about(chat))) _check(chat, news);
  }

  void _check(CaseFolded chat, [Set<int> news = const {}]) {
    if (_isDisposed) return;
    if (_waiting[chat] case final waiting?) return waiting.addAll(news);
    _waiting[chat] = {...news};
    _checks = inOrder(_checks, () => _update(chat, _waiting.remove(chat)!));
  }

  Future<void> _update(CaseFolded chat, Set<int> news) async {
    final unread = await _unreadIn(chat);
    if (_isDisposed) return;
    final before = _shown[_about(chat)];
    // A push can come later than the one behind it.
    final isNews = unread.any((saved) => news.contains(saved.id));
    if (before != null && !isNews) {
      final saysMore =
          before.messages == null || unread.isEmpty && before.note != null;
      if (saysMore && !await _isOver(chat, before, unread)) return;
    }
    if (unread.isEmpty) {
      return before == null ? null : await _remove(_about(chat));
    }
    if (before == null && (!isNews || _isLookingAt(_session, chat))) return;
    await _show(chat, unread, isNews: isNews, wantsSound: isNews);
  }

  /// Whether the reader is done with a notification that says more than the
  /// history can tell us, since not every chat is saved.
  Future<bool> _isOver(
    CaseFolded chat,
    NotifiedText shown,
    List<SavedMessage> unread,
  ) async {
    if (!_isWanted(chat)) return true;
    for (final history in _histories) {
      final about = await ifReadable(history.about(_session.keyOf(chat)));
      if (about?.readMs case final readMs? when readMs >= shown.shownMs) {
        return true;
      }
    }
    return unread.isEmpty && !shown.wasEncrypted && await _session.isKept(chat);
  }

  Future<void> _remove(NotifiedChat about) async {
    _shown.remove(about);
    await removeNotification(about);
  }

  /// The answers in it would go out under another name now.
  void _onAccount() => _checks = inOrder(_checks, () async {
    for (final chat in _shownHere) {
      await _remove(_about(chat));
    }
  });

  void _onEvents(List<ObbyEvent> events) {
    for (final event in events) {
      if (event
          case ObbyEventModelChanged(
            change: ModelChangeNickChanged(:final from, :final to) ||
                ModelChangeChannelRenamed(:final from, :final to),
          )
          when _shown.containsKey(_about(_session.fold(from)))) {
        _checks = inOrder(
          _checks,
          () => _move(_session.fold(from), _session.fold(to)),
        );
      } else if (event case ObbyEventModelChanged(
        change: ModelChangeReadMarkerMoved(
          :final target,
          readMarker: ReadMarkerAt(:final timeMs),
        ),
      )) {
        final about = _about(_session.fold(target));
        // A chat that is only on the screen has no history to tell us.
        _checks = inOrder(_checks, () async {
          final shown = _shown[about];
          if (shown != null && timeMs >= shown.shownMs) await _remove(about);
        });
      }
    }
  }

  Future<void> _move(CaseFolded from, CaseFolded to) async {
    await _session.finishSaving();
    // Two chats that become one by name keep their own messages.
    if (from == to || (await _unreadIn(from)).isNotEmpty) return;
    final wasThere = (await shownNotifications()).containsKey(_about(from));
    final before = _shown[_about(from)];
    final unread = await _unreadIn(to);
    if (unread.isEmpty && before?.messages == null) return;
    await _remove(_about(from));
    if (!wasThere || unread.isEmpty || _isDisposed) return;
    await _show(to, unread, before: before, isNews: true);
  }

  /// Shows what waits in the chat. After a [press] that can be nothing, and we
  /// show it again for the [note] or for the [answer].
  Future<void> _show(
    CaseFolded chat,
    List<SavedMessage> unread, {
    Press? press,
    NotifiedMessage? answer,
    String? note,
    NotifiedText? before,
    bool isNews = false,
    bool wantsSound = false,
  }) async {
    final about = _about(chat);
    final l10n = phoneL10n();
    final parser = MessageParser(
      linkLabel: ChatLink.labelOf,
      readsMarkdown: _values.of(Setting.renderMarkdown).value,
    );
    before ??= _shown[about];
    final isChannel = _session.isChannel(chat);
    final now = (
      messages: [
        for (final SavedMessage(
              message: ChatMessage(:sender, :text, :encryption, :key),
            )
            in unread)
          (
            sender: shownName(sender),
            text: encryption == null
                ? _cut(removeHidden(parser.parse(text).oneLine))
                : l10n.notificationNew,
            timeMs: key.timeMs,
          ),
      ],
      answer: press == null ? before?.answer : answer,
      note: press == null ? before?.note : note,
      shownMs: unread.lastOrNull?.place.timeMs ?? press!.shownMs,
      wasEncrypted:
          (press?.wasEncrypted ?? false) ||
          unread.any((saved) => saved.message.encryption != null),
      isStranger: (before?.isStranger ?? true) && await _isStranger(chat),
    );
    if (press == null &&
        !isNews &&
        now.note == before?.note &&
        now.answer == before?.answer &&
        listEquals(now.messages, before?.messages)) {
      return;
    }
    final name = await _nameOf(chat);
    if (_isDisposed) return;
    if (isNews) _shown.remove(about);
    _shown[about] = now;
    while (_shown.length > _mostChats) {
      final least = _shown.entries.firstWhereOrNull(
        (it) => it.value.isStranger,
      );
      await _remove(least?.key ?? _shown.keys.first);
    }
    if (!_shown.containsKey(about)) return;
    final makesSound =
        wantsSound && _maySound(chat, press == null ? now.shownMs : null);
    await showNotification(
      about,
      messages: [...now.messages, ?now.answer],
      note: now.note,
      me: shownName(_values.of(Setting.nick, server: _server).value),
      channel: isChannel ? shownName(name) : null,
      network: shownName(nameOfServer(_values, _server)),
      hidden: l10n.notificationNew,
      kind: l10n.notificationKind,
      answer: l10n.chatReply,
      canAnswer: !unread.any(_isForFew),
      markRead: l10n.channelsMarkRead,
      shownMs: now.shownMs,
      isEncrypted: now.wasEncrypted,
      account: isChannel
          ? null
          : unread.isEmpty
          ? press!.account
          : unread.last.message.account,
      isNews: isNews,
      makesSound: makesSound,
    );
  }

  /// Also takes note of the sound. A message has the time [atMs].
  bool _maySound(CaseFolded chat, int? atMs) {
    final now = _now();
    final ShownNotifications(soundedAt: last, :soundedMs) = _notified;
    if (last != null && now.difference(last).abs() < _quietForAll) return false;
    if (atMs != null) {
      final lastHereMs = soundedMs[_about(chat)];
      if (lastHereMs != null && (atMs - lastHereMs).abs() < _quietMs) {
        return false;
      }
      soundedMs[_about(chat)] = atMs;
    }
    _notified.soundedAt = now;
    return true;
  }

  /// Whether this is somebody whom the reader never wrote to.
  Future<bool> _isStranger(CaseFolded chat) async {
    if (_session.isChannel(chat)) return false;
    for (final history in _histories) {
      if (await ifReadable(history.hasOwnMessage(_session.keyOf(chat))) ??
          false) {
        return false;
      }
    }
    return true;
  }

  /// Everybody in the chat would read the answer.
  static bool _isForFew(SavedMessage saved) =>
      saved.message.context != null || saved.message.recipient != null;

  /// Does what the reader pressed. Returns false when it has to wait.
  Future<bool> press(Press press) async {
    if (press.answer case final answer?) {
      await (_answers[press.id] ??= _answer(press, answer));
      return true;
    }
    if (!await _session.untilOpen(press.about.chat, toWrite: false)) {
      return false;
    }
    await _markRead(press);
    return true;
  }

  Future<void> _markRead(Press press) async {
    _session.send(
      CommandMarkRead(target: press.about.chat, atMs: press.shownMs),
    );
    await _session.settle();
    if (_shown[press.about] case final shown?) {
      _shown[press.about] = (
        messages: const [],
        answer: null,
        note: null,
        shownMs: shown.shownMs,
        wasEncrypted: shown.wasEncrypted,
        isStranger: shown.isStranger,
      );
    }
    _check(press.about.chat);
    await _checks;
  }

  Future<void> _showAnswer(
    Press press, {
    NotifiedMessage? answer,
    String? note,
  }) => _checks = inOrder(
    _checks,
    () async => await _show(
      press.about.chat,
      await _unreadIn(press.about.chat),
      press: press,
      answer: answer,
      note: note,
      isNews: note != null,
      wantsSound: note != null,
    ),
  );

  /// The answer as others may read it on the screen of this phone, or null when
  /// that is not for them.
  Future<NotifiedMessage?> _openAnswer(Press press, String text) async =>
      press.wasEncrypted ||
          canHoldSecret(text) ||
          !await _session.sendsPlain(press.about.chat)
      ? null
      : (
          sender: null,
          text: _cut(removeHidden(text)),
          timeMs: press.time.millisecondsSinceEpoch,
        );

  /// Says [text] in the chat, which is then read as far as the notification
  /// showed it. Whatever goes wrong, the notification tells.
  Future<void> _answer(Press press, String text) async {
    final chat = press.about.chat;
    final l10n = phoneL10n();
    // Null while nobody knows, as when an earlier run ended before it heard.
    bool? hasFailed;
    try {
      final wasHeld = _heldAnswers.value.contains(press.id);
      if (!wasHeld && _sentAnswers.value.contains(press.id)) return;
      hasFailed = true;
      if (wasHeld) return;
      // Android keeps a notification that was answered until it changes.
      await _showAnswer(press, answer: await _openAnswer(press, text));
      if (!await _maySend(press, text)) {
        _drafts.add(
          _server,
          chat,
          Draft(text: text),
          isKept:
              !press.wasEncrypted &&
              !canHoldSecret(text) &&
              await _session.isKept(chat),
        );
        return;
      }
      final command = _session.say(
        await _nameOf(chat),
        messageOf(text),
        answered: null,
      );
      await _remember(press, _sentAnswers);
      hasFailed = null;
      final isSent = await _session.sendAndHear(command);
      hasFailed = isSent == null ? null : !isSent;
      if (hasFailed == false) await _markRead(press);
    } finally {
      if (hasFailed ?? false) await _remember(press, _heldAnswers);
      if (hasFailed != false) {
        final answer = await _openAnswer(press, text);
        await _showAnswer(
          press,
          answer: answer,
          note: hasFailed == null
              ? l10n.chatNotConfirmed
              : answer == null
              ? l10n.notificationWriteAgain
              : l10n.chatNotSent,
        );
      }
    }
  }

  late final ValueNotifier<List<String>> _sentAnswers = _values.of(
    Setting.sentAnswers,
  );
  late final ValueNotifier<List<String>> _heldAnswers = _values.of(
    Setting.heldAnswers,
  );

  /// The system can run a press again after this run was stopped.
  Future<void> _remember(
    Press press,
    ValueNotifier<List<String>> answers,
  ) async {
    final others = answers.value.where((id) => id != press.id).toList();
    answers.value = [
      ...others.skip(max(0, others.length - _mostSavedAnswers + 1)),
      press.id,
    ];
    await _values.file.save();
  }

  Future<bool> _maySend(Press press, String text) async {
    final chat = press.about.chat;
    return TypedCommand.read(text) == null &&
        await _session.untilOpen(chat) &&
        DateTime.now().difference(press.time).abs() < _longestWait &&
        await _session.mayAnswer(
          chat,
          wasEncrypted: press.wasEncrypted,
          account: press.account,
        );
  }

  bool _isWanted(CaseFolded chat) {
    final isMuted = _values.of(Setting.muted, server: _server, chat: chat);
    if (_mutes.add(isMuted)) isMuted.addListener(_checkShown);
    return _values.of(Setting.showNotifications).value && !isMuted.value;
  }

  /// What the reader wants to hear of in this chat, the oldest first. In a
  /// channel that is only what is about them.
  Future<List<SavedMessage>> _unreadIn(CaseFolded chat) async {
    if (!_isWanted(chat)) return const [];
    final weight = !_session.isChannel(chat)
        ? 1
        : _values.of(Setting.highlightMentions).value
        ? 2
        : 3;
    return await _newestUnread(chat, weight: weight, limit: _mostShown);
  }

  /// The oldest first.
  Future<List<SavedMessage>> _newestUnread(
    CaseFolded chat, {
    required int weight,
    required int limit,
  }) async {
    final found = [
      for (final history in _histories)
        ?await ifReadable(
          history.unread(_session.keyOf(chat), weight: weight, limit: limit),
        ),
    ];
    final readMs = found.map((it) => it.readMs).nonNulls.maxOrNull;
    // Both can have the same message.
    final all = {
      for (final (readMs: _, :messages) in found)
        for (final saved in messages) saved.id: saved,
    }.values;
    // Until we know what was read, only what we heard ourselves is new in a
    // channel.
    bool isNew(SavedMessage saved) => switch (readMs) {
      null => !_session.isChannel(chat) || !saved.message.historical,
      final readMs => saved.place.timeMs > readMs,
    };
    final newest = all
        .where(isNew)
        .sortedByCompare(
          (saved) => saved.place,
          (a, b) => a.timeMs == b.timeMs ? b.id - a.id : b.timeMs - a.timeMs,
        );
    return newest.take(limit).toList().reversed.toList();
  }

  /// We only have the folded name, while the server and our list know how it is
  /// written.
  Future<String> _nameOf(CaseFolded chat) async =>
      (await _session.readTarget(chat))?.name ??
      _values
          .of(Setting.joinedChannels, server: _server)
          .value
          .firstWhereOrNull((name) => _session.fold(name) == chat) ??
      chat;

  /// The chat as the reader knows it, and the oldest message there that its
  /// notification told of. A private chat opens at what is new by itself.
  Future<({String name, SearchHit? goal})> placeIn(CaseFolded chat) async {
    final unread = _session.isChannel(chat)
        ? await _unreadIn(chat)
        : const <SavedMessage>[];
    return (
      name: await _nameOf(chat),
      goal: unread.isEmpty
          ? null
          : (chat: _session.keyOf(chat), message: unread.first),
    );
  }

  static String _cut(String text) =>
      String.fromCharCodes(text.runes.take(_longestText));

  /// Takes them all away with [isGone], when the server is not ours any more.
  void dispose({required bool isGone}) {
    _isDisposed = true;
    unawaited(_changes.cancel());
    unawaited(_events.cancel());
    _account.removeListener(_onAccount);
    _settings.removeListener(_checkShown);
    _session.departures.removeListener(_checkShown);
    for (final isMuted in _mutes) {
      isMuted.removeListener(_checkShown);
    }
    if (!isGone) return;
    for (final chat in _shownHere) {
      unawaited(_remove(_about(chat)));
    }
  }
}
