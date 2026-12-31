import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/shell/chat_media.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/data/settings/media_rules.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/notices_view.dart';
import 'package:obby_mobile/features/chat/search/search_result.dart';
import 'package:obby_mobile/features/chat/server_notice.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';

import 'leak_messages.dart';

/// Shows [messages] the way the app does, with everything beside the text that
/// can be loaded.
class LeakChat extends StatelessWidget {
  new({
    required this.messages,
    required this.gate,
    required this.values,
    required this.player,
    super.key,
  });

  static const server = 'net';

  final List<LeakMessage> messages;
  final Gate gate;
  final ValueStore values;
  final MediaPlayer player;
  final _parser = MessageParser(linkLabel: ChatLink.labelOf);

  /// Each message has an emoji pack of its own.
  late final Map<String, ChatMedia> _media = {
    for (final message in messages)
      message.path: ChatMedia(
        ServerMedia(values, gate, server)
          ..usePacks(network: message.emojiPack, chats: const {}),
        player,
        '#general',
      ),
  };

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: messages.length,
    itemBuilder: (context, index) =>
        SelectionArea(child: _row(messages[index])),
  );

  Widget _row(LeakMessage message) => Column(
    key: ValueKey(message.path),
    children: [
      ChatRow(_lineOf(message), scope: _scopeOf(message)),
      NoticeRow(
        ServerNotice(id: 0, time: DateTime(2026), text: message.text),
        onIrcLink: (_) {},
      ),
      ChatRow(
        _lineOf(message, send: _refusedWith(message.text)),
        scope: _scopeOf(message),
      ),
      _found(_lineOf(message).message, _scopeOf(message)),
    ],
  );

  Widget _found(ChatMessage message, ChatScope scope) => SearchResult(
    message,
    search: HistorySearch(text: message.text),
    parser: _parser,
    place: [message.text],
    person: scope.personOf(message.sender),
    fold: scope.fold,
    avatars: scope.avatars,
    onTap: () {},
  );

  /// The message replies to itself, so its text is in the quote as well.
  ChatLine _lineOf(LeakMessage message, {PendingSend? send}) {
    final shown = ChatMessage(
      key: const MessageKey(timeMs: 0, seq: 0),
      msgid: message.path,
      sender: 'mallory',
      kind: const MessageKindPrivmsg(),
      text: message.text,
      mentionsMe: false,
      ignored: false,
      tags: const {},
      historical: false,
      own: false,
      pushed: false,
      replyTo: message.path,
      invokedBy: BotInvocation(
        nick: message.text,
        command: message.text,
        options: {'text': message.text},
      ),
      reactions: {
        message.text: const ['mallory'],
      },
      linkPreview: LinkPreview(
        title: message.text,
        snippet: message.text,
        image: message.previewImage,
      ),
    );
    return ChatLine(
      [SavedMessage(id: 0, message: shown)],
      startsGroup: true,
      repliedTo: shown,
      send: send,
    );
  }

  static PendingSend _refusedWith(String text) => PendingSend(
    id: 0,
    chat: 0,
    timeMs: 0,
    command: CommandSend(id: 0, target: '#general', text: text),
    failure: jsonEncode(SendFailureRefused(code: '404', text: text).toJson()),
    isPrivate: false,
  );

  ChatScope _scopeOf(LeakMessage message) {
    final media = _media[message.path]!;
    return ChatScope(
      target: '#general',
      me: 'maya',
      can: const Abilities(
        reply: true,
        react: true,
        unreact: true,
        delete: true,
      ),
      send: (_) {},
      sendAgain: (_, {required mayBePlain}) {},
      forgetSend: (_) {},
      onReply: (_) {},
      recentEmoji: ValueNotifier(const []),
      emojiTone: ValueNotifier(0),
      fold: (name) => name,
      targetOf: (_) => ValueNotifier(null),
      keys: ValueNotifier(.ready),
      personOf: (nick) => ValueNotifier(
        Person(
          nick: nick,
          bot: false,
          operator: false,
          metadata: {'avatar': ?message.avatar, 'display-name': message.text},
        ),
      ),
      parser: _parser,
      ignores: (_) => false,
      hostsOf: (_) => ValueNotifier(null),
      avatars: (_, metadata, fallback) =>
          _avatarAt(metadata['avatar']) ?? fallback,
      onReplyTo: (_) {},
      onPerson: (_) {},
      onIrcLink: (_) {},
      messages: ValueNotifier([for (final it in messages) _lineOf(it).message]),
      media: media.show,
      loaderOf: media.loaderAt,
      fileActions: media.actionsFor,
      thumbnail: media.thumbnailOf,
      previewImages: media.previewImage,
      emoji: media.emoji,
    );
  }

  Widget? _avatarAt(String? address) {
    final link = address == null ? null : ChatLink.parse(address);
    if (link == null) return null;
    final rules = gateContextOf(values, server);
    return switch (decide(link, MediaUse.avatar, rules)) {
      LoadIt(:final url) => Image(
        image: GatedImage(url, gate: gate, longestSide: 300),
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      ShowLink() => null,
    };
  }
}
