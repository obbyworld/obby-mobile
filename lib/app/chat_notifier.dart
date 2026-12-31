import 'dart:async';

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

/// Shows what waits in each chat of one server as a notification of the phone.
///
/// It comes from the history, by the same marks that count what is unread. So
/// it goes by itself once the chat is read on any device, muted or deleted.
final class ChatNotifier {
  new(
    this._session,
    this._values,
    this._drafts,
    this._histories, {
    required this._isLookingAt,
  }) {
    _changes = _session.changes.listen(_onChange);
    _settings.addListener(_checkShown);
    _session.departures.addListener(_checkShown);
    _checks = inOrder(_checks, _findShown);
  }

  final Session _session;
  final ValueStore _values;
  final Drafts _drafts;
  final List<HistoryReader> _histories;
  final IsLookingAt _isLookingAt;
  late final StreamSubscription<void> _changes;
  late final Listenable _settings = Listenable.merge([
    _values.of(Setting.showNotifications),
    _values.of(Setting.highlightMentions),
  ]);

  /// What each notification says now, which we do not know of one that an
  /// earlier run left.
  final Map<CaseFolded, List<NotifiedMessage>> _shown = {};
  final Set<ValueNotifier<bool>> _mutes = {};

  /// Why the last answer to a chat did not go out.
  final Map<CaseFolded, String> _notes = {};

  /// The chats to look at again, and what just came there.
  final Map<CaseFolded, Set<int>> _waiting = {};
  Future<void> _checks = Future.value();
  bool _isDisposed = false;

  static const _mostShown = 8;
  static const _longestText = 1000;

  String get _server => _session.server;

  Future<void> _findShown() async {
    for (final NotifiedChat(:server, :chat) in await shownNotifications()) {
      if (server == _server) _shown[chat] = const [];
    }
    _checkShown();
  }

  void _checkShown() => _shown.keys.forEach(_check);

  void _onChange(ChatChanges change) {
    final (chat: (network: _, target: chat), :added, edited: _) = change;
    if (chat.isEmpty) return _checkShown();
    final news = {
      for (final SavedMessage(:id, :message) in added)
        if (!message.historical && !message.own) id,
    };
    if (news.isNotEmpty || _shown.containsKey(chat)) _check(chat, news);
  }

  void _check(CaseFolded chat, [Set<int> news = const {}]) {
    if (_isDisposed) return;
    if (_waiting[chat] case final waiting?) return waiting.addAll(news);
    _waiting[chat] = {...news};
    _checks = inOrder(_checks, () => _update(chat, _waiting.remove(chat)!));
  }

  Future<void> _update(CaseFolded chat, Set<int> news) async {
    final unread = await _unreadIn(chat);
    final shown = _shown[chat];
    if (_isDisposed) return;
    if (unread.isEmpty) {
      _shown.remove(chat);
      _notes.remove(chat);
      if (shown != null) await removeNotification(NotifiedChat(_server, chat));
      return;
    }
    final isNews = news.contains(unread.last.id);
    if (shown == null && (!isNews || _isLookingAt(_session, chat))) return;
    await _show(chat, unread, isNews: isNews);
  }

  Future<void> _show(
    CaseFolded chat,
    List<SavedMessage> unread, {
    required bool isNews,
    bool isEncrypted = false,
  }) async {
    final l10n = phoneL10n();
    final parser = MessageParser(
      linkLabel: ChatLink.labelOf,
      readsMarkdown: _values.of(Setting.renderMarkdown).value,
    );
    final messages = [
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
    ];
    if (!isNews && listEquals(messages, _shown[chat])) return;
    _shown[chat] = messages;
    await showNotification(
      NotifiedChat(_server, chat),
      messages: messages,
      note: _notes[chat],
      me: shownName(_values.of(Setting.nick, server: _server).value),
      channel: _session.isChannel(chat) ? shownName(await _nameOf(chat)) : null,
      network: shownName(nameOfServer(_values, _server)),
      hidden: l10n.notificationNew,
      kind: l10n.notificationKind,
      answer: l10n.chatReply,
      markRead: l10n.channelsMarkRead,
      isEncrypted:
          isEncrypted ||
          unread.any((saved) => saved.message.encryption != null),
      isNews: isNews,
    );
  }

  /// Marks all of the chat as read. Returns false while the server is out of
  /// reach.
  Future<bool> markRead(CaseFolded chat) async {
    if (!await _session.untilOpen(chat)) return false;
    final newest = await _newestUnread(chat, weight: 1, limit: 1);
    if (newest.isEmpty) return true;
    _session.send(
      CommandMarkRead(target: chat, atMs: newest.single.place.timeMs),
    );
    await _session.settle();
    return true;
  }

  /// Says [text] in the chat, which is then read. When it does not go out, the
  /// chat keeps it and the notification tells. When [isEncrypted], the reader
  /// answered to something encrypted.
  Future<void> answer(
    CaseFolded chat,
    String text, {
    required bool isEncrypted,
  }) async {
    final l10n = phoneL10n();
    final isSaid =
        TypedCommand.read(text) == null &&
        await _session.untilOpen(chat) &&
        await _session.mayAnswer(chat, isEncrypted: isEncrypted);
    if (!isSaid) {
      _drafts.add(
        _server,
        chat,
        Draft(text: text),
        isKept: !canHoldSecret(text) && await _session.isKept(chat),
      );
      return await _tell(chat, l10n.chatNotSent, isEncrypted: isEncrypted);
    }
    final ended = await _session.sendAndHear(
      _session.say(await _nameOf(chat), messageOf(text), answered: null),
    );
    if (ended is ObbyEventSendConfirmed) {
      _notes.remove(chat);
      await markRead(chat);
      return;
    }
    await _tell(
      chat,
      ended == null ? l10n.chatNotConfirmed : l10n.chatNotSent,
      isEncrypted: isEncrypted,
    );
  }

  Future<void> _tell(
    CaseFolded chat,
    String note, {
    required bool isEncrypted,
  }) async {
    _notes[chat] = note;
    final unread = await _unreadIn(chat);
    await _show(chat, unread, isNews: true, isEncrypted: isEncrypted);
  }

  /// What the reader wants to hear of in this chat, the oldest first. In a
  /// channel that is only what is about them.
  Future<List<SavedMessage>> _unreadIn(CaseFolded chat) async {
    final isMuted = _values.of(Setting.muted, server: _server, chat: chat);
    if (_mutes.add(isMuted)) isMuted.addListener(_checkShown);
    if (!_values.of(Setting.showNotifications).value || isMuted.value) {
      return const [];
    }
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
    _settings.removeListener(_checkShown);
    _session.departures.removeListener(_checkShown);
    for (final isMuted in _mutes) {
      isMuted.removeListener(_checkShown);
    }
    if (!isGone) return;
    for (final chat in _shown.keys) {
      unawaited(removeNotification(NotifiedChat(_server, chat)));
    }
  }
}
