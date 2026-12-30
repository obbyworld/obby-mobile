import 'package:flutter/services.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:url_launcher/url_launcher.dart';

/// What the reader has to see before a link opens. `shownAs` is the text of
/// the link when it names another host than `host`.
typedef LinkQuestion = ({
  String host,
  String address,
  String? shownAs,
  bool hasLogin,
  bool isLookalike,
  bool isPlaintext,
});

/// A link the reader agreed to open. Only [confirmLink] makes one.
final class ConfirmedLink {
  const new _(this._link);

  final ExternalLink _link;
}

/// Asks the reader about [link], which was tapped as [shownText].
Future<ConfirmedLink?> confirmLink(
  ExternalLink link, {
  required String shownText,
  required Future<bool> Function(LinkQuestion question) ask,
}) async {
  final agreed = await ask((
    host: link.host,
    address: link.address,
    shownAs: claimsAnotherHost(shownText, link)
        ? revealHidden(shownText)
        : null,
    hasLogin: link.hasLogin,
    isLookalike: link.isLookalike,
    isPlaintext: link.isPlaintext,
  ));
  return agreed ? ConfirmedLink._(link) : null;
}

/// Hands the link to the system. False when no app can open it.
Future<bool> openLink(ConfirmedLink link) async {
  try {
    return await launchUrl(
      Uri.parse(link._link.address),
      mode: LaunchMode.externalApplication,
    );
  } on PlatformException {
    return false;
  }
}
