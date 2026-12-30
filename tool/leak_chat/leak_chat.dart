import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/open_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';
import 'package:obby_mobile/ui/message_text/trusted_pictures.dart';

import 'leak_messages.dart';

/// Shows [messages] the way the app does, with everything beside the text that
/// can be loaded.
class LeakChat extends StatelessWidget {
  new({
    required this.messages,
    required this.gate,
    required this.gateContext,
    super.key,
  });

  final List<LeakMessage> messages;
  final Gate gate;
  final GateContext gateContext;
  final _parser = MessageParser(linkLabel: ChatLink.labelOf);

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: messages.length,
    itemBuilder: (context, index) =>
        SelectionArea(child: _row(context, messages[index])),
  );

  Widget _row(BuildContext context, LeakMessage message) => ListTile(
    key: ValueKey(message.path),
    leading: SizedBox.square(
      dimension: 40,
      child: _image(_trusted(message.avatar, MediaUse.avatar)),
    ),
    title: MessageText(
      _parser.parse(message.text),
      onLink: (address, shownText) => _open(context, address, shownText),
      emoji: TrustedPictures<TrustedUrl>(
        trust: (_) => _emojiOf(message),
        build: (_, url) => _image(url),
      ),
      pictures: TrustedPictures<TrustedUrl>(
        trust: (address) => _trusted(address, MediaUse.media),
        build: (_, url) => _image(url),
      ),
    ),
    subtitle: Column(
      children: [
        _image(_trusted(message.previewImage, MediaUse.previewImage)),
        for (final word in message.text.split(RegExp(r'\s')))
          _image(_trusted(word, MediaUse.media)),
      ],
    ),
  );

  TrustedUrl? _trusted(String? address, MediaUse use) {
    final link = address == null ? null : ChatLink.parse(address);
    if (link == null) return null;
    return switch (decide(link, use, gateContext)) {
      LoadIt(:final url) => url,
      ShowLink() => null,
    };
  }

  TrustedUrl? _emojiOf(LeakMessage message) {
    final pack = _trusted(message.emojiPack, MediaUse.emojiPack);
    if (pack == null) return null;
    return switch (decideEmojiImage(message.emojiImage!, pack, gateContext)) {
      LoadIt(:final url) => url,
      ShowLink() => null,
    };
  }

  Widget _image(TrustedUrl? url) => url == null
      ? const SizedBox.shrink()
      : Image(
          image: GatedImage(url, gate: gate, longestSide: 300),
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );

  Future<void> _open(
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
}
