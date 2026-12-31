import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/open_link.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';

/// Opens an address from a message. It leaves the app only once the reader
/// agreed. With [onLoad] they can have it in the chat.
Future<void> openChatLink(
  BuildContext context,
  ValueChanged<ServerLink> onIrcLink,
  String address,
  String shownText, {
  VoidCallback? onLoad,
}) async {
  switch (ChatLink.parse(address)) {
    case null:
      return;
    case final ServerLink link:
      onIrcLink(link);
    case final ExternalLink link:
      final confirmed = await confirmLink(
        link,
        shownText: shownText,
        ask: (link, shownAs) => askToOpenLink(context, (
          host: link.host,
          address: link.address,
          shownAs: shownAs,
          hasLogin: link.hasLogin,
          isLookalike: link.isLookalike,
          isPlaintext: link.isPlaintext,
        ), onLoad: onLoad),
      );
      if (confirmed != null) await openLink(confirmed);
  }
}
