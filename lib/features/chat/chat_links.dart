import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/open_link.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';

/// Opens an address from a message in another app, once the reader agreed.
Future<void> openChatLink(
  BuildContext context,
  String address,
  String shownText,
) async {
  final link = ChatLink.parse(address);
  if (link is! ExternalLink) return;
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
