import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/message_media.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/sound_actions.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/features/media/viewer/copy_picture.dart';
import 'package:obby_mobile/features/media/viewer/picture_viewer.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';

/// What a chat needs of the media of its server.
final class ChatMedia {
  const new(this.media, this.player, this.chat);

  final ServerMedia media;
  final MediaPlayer player;
  final CaseFolded chat;

  Gate get _gate => media.gate;

  Widget? previewImage(BuildContext context, String address) =>
      switch (media.previewImageAt(chat, address)) {
        final url? => SmallPicture(url, gate: _gate, side: 80),
        null => null,
      };

  Widget? emoji(BuildContext context, String name) =>
      switch (media.emojiAt(chat, name)) {
        final url? => SmallPicture(
          url,
          gate: _gate,
          side: 40,
          fit: BoxFit.contain,
          fallback: FittedBox(child: Text(':$name:')),
        ),
        null => null,
      };

  /// What a tap on a link can show in the chat. What is there already needs
  /// nothing.
  VoidCallback? loaderAt(String address) => switch (ChatLink.parse(address)) {
    final WebLink link
        when link.namedKind != null && media.mediaAt(chat, link) == null =>
      media.loaderOf(chat, link),
    _ => null,
  };

  /// The first picture of [message], small, for a quote of it.
  Widget? thumbnailOf(ChatMessage message, ParsedMessage parsed) {
    for (final it in mediaIn(message, parsed, media, chat)) {
      if (it.kind == MediaKind.image) {
        return SmallPicture(it.allowed.url, gate: _gate, side: 36);
      }
    }
    return null;
  }

  /// What the menu of [message] offers for its sound, which has no viewer.
  List<RowAction> actionsFor(
    BuildContext context,
    ChatMessage message,
    ParsedMessage parsed,
  ) => switch ([
    for (final it in mediaIn(message, parsed, media, chat))
      if (it.kind == MediaKind.audio) it,
  ]) {
    [final sound] => soundActions(context, sound, _gate),
    // Nothing would say which one of them it means.
    _ => const [],
  };

  void close() {
    // The files of such a chat go with it.
    if (!media.keepsHistory || player.playable?.media.file != null) {
      player.leave(media.server, chat: chat);
    }
    media.close(chat);
    if (hasCopyOnDisk) unawaited(deleteCopiedPicture());
  }

  Widget show(
    BuildContext context,
    ChatMessage message,
    ParsedMessage parsed,
    ChatScope scope, {
    required Widget Function(ParsedMessage said) text,
    Widget? preview,
  }) => MessageMedia(
    message: message,
    parsed: parsed,
    media: media,
    player: player,
    chat: chat,
    text: text,
    preview: preview,
    onOpen: (picture) => _view(context, picture, scope),
    onLink: (link, text, onLoad) =>
        _ask(context, scope, link, text, onLoad: onLoad),
  );

  /// Shows [opened] in full, between the other pictures of the chat.
  void _view(BuildContext context, LinkedMedia opened, ChatScope scope) {
    final pictures = [
      for (final message in scope.messages.value)
        for (final it in mediaIn(
          message,
          scope.parser.parse(message.text),
          media,
          chat,
        ))
          if (it.kind == MediaKind.image) it,
    ];
    final first = pictures.indexWhere(
      (it) =>
          it.link.address == opened.link.address &&
          _isSame(it.message, opened.message),
    );
    unawaited(
      showPictureViewer(
        context,
        PictureViewer(
          first < 0 ? [opened] : pictures,
          first: max(first, 0),
          gate: _gate,
          changes: Listenable.merge([media, scope.messages]),
          allowed: (picture) => _isDeleted(picture.message, scope)
              ? null
              : media.mediaAt(chat, picture.link, file: picture.file),
          onLink: (context, picture) =>
              _ask(context, scope, picture.link, picture.text),
          onRetry: (context, picture, movedTo) {
            final LinkedMedia(:link, :file, :text) = picture;
            final load = media.loaderOf(
              chat,
              link,
              file: file,
              movedTo: movedTo,
            );
            movedTo == null
                ? load?.call()
                : _ask(context, scope, movedTo, text, onLoad: load);
          },
        ),
      ),
    );
  }

  static void _ask(
    BuildContext context,
    ChatScope scope,
    ChatLink link,
    String text, {
    VoidCallback? onLoad,
  }) => unawaited(
    openChatLink(context, scope.onIrcLink, link.address, text, onLoad: onLoad),
  );

  static bool _isDeleted(ChatMessage message, ChatScope scope) => scope
      .messages
      .value
      .any((it) => it.redacted != null && _isSame(it, message));

  static bool _isSame(ChatMessage one, ChatMessage other) =>
      one.key.timeMs == other.key.timeMs && one.key.seq == other.key.seq;
}
