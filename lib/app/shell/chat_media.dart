import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/message_media.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';

/// What a chat needs of the pictures of its server.
extension ChatMedia on ServerMedia {
  Widget? previewImage(BuildContext context, String address) =>
      switch (previewImageAt(address)) {
        final url? => SmallPicture(url, gate: gate, side: 80),
        null => null,
      };

  Widget? emoji(CaseFolded chat, String name) => switch (emojiAt(chat, name)) {
    final TrustedUrl url => SmallPicture(
      url,
      gate: gate,
      side: 40,
      fit: BoxFit.contain,
      fallback: FittedBox(child: Text(':$name:')),
    ),
    null => null,
  };

  /// What a tap on a link can show in the chat. A picture that is there needs
  /// nothing.
  VoidCallback? loaderAt(String address) => switch (ChatLink.parse(address)) {
    final WebLink link when link.namesPicture && pictureAt(link) == null =>
      loaderOf(link),
    _ => null,
  };

  Widget show(
    BuildContext context,
    ChatMessage message,
    ParsedMessage parsed,
    ChatScope scope, {
    required Widget text,
    Widget? preview,
  }) => MessageMedia(
    message: message,
    parsed: parsed,
    media: this,
    text: text,
    preview: preview,
    onOpen: (_) {},
    onLink: (link, text, onLoad) => unawaited(
      openChatLink(
        context,
        scope.onIrcLink,
        link.address,
        text,
        onLoad: onLoad,
      ),
    ),
  );
}
