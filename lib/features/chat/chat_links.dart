import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/open_link.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';

/// Opens an address from a message. It leaves the app only once the reader
/// agreed.
Future<void> openChatLink(
  BuildContext context,
  ChatScope scope,
  String address,
  String shownText,
) async {
  switch (ChatLink.parse(address)) {
    case null:
      return;
    case final ServerLink link:
      scope.onIrcLink(link);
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
        )),
      );
      if (confirmed != null) await openLink(confirmed);
  }
}
