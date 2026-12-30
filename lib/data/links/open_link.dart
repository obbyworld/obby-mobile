import 'package:flutter/services.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:url_launcher/url_launcher.dart';

/// A link the reader agreed to open. Only [confirmLink] makes one.
final class ConfirmedLink {
  const new _(this._link);

  final ExternalLink _link;
}

/// Asks the reader about [link], which was tapped as [shownText]. `shownAs` is
/// the other host that the text names, if it does.
Future<ConfirmedLink?> confirmLink(
  ExternalLink link, {
  required String shownText,
  required Future<bool> Function(ExternalLink link, String? shownAs) ask,
}) async => await ask(link, claimedHost(shownText, link))
    ? ConfirmedLink._(link)
    : null;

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
