import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const _gap = 4.0;
const _mostTiles = 4;

/// A picture that a message links to.
typedef LinkedPicture = ({
  ChatLink link,
  String text,
  AllowedPicture allowed,
  ChatMessage message,
});

/// The pictures of [message] that may load in [chat], each address once.
List<LinkedPicture> picturesOf(
  ChatMessage message,
  ParsedMessage parsed,
  ServerMedia media,
  CaseFolded chat,
) {
  if (message.encryption != null || message.redacted != null) return const [];
  final pictures = <String, LinkedPicture>{};
  for (final MapEntry(key: target, value: text) in parsed.links.entries) {
    final link = _pictureLinkOf(target);
    final allowed = link == null ? null : media.pictureAt(chat, link);
    if (allowed == null) continue;
    pictures[link!.address] ??= (
      link: link,
      text: text,
      allowed: allowed,
      message: message,
    );
  }
  return [...pictures.values];
}

ChatLink? _pictureLinkOf(PieceTarget target) =>
    switch (ChatLink.parse(target.value)) {
      final WebLink link
          when target.kind == TargetKind.picture || link.namesPicture =>
        link,
      _ => null,
    };

/// A message with the pictures it links to below its [text], or in place of it
/// when it says nothing else.
class MessageMedia extends StatelessWidget {
  const new({
    required this.message,
    required this.parsed,
    required this.media,
    required this.chat,
    required this.text,
    required this.preview,
    required this.onOpen,
    required this.onLink,
    super.key,
  });

  final ChatMessage message;
  final ParsedMessage parsed;
  final ServerMedia media;
  final CaseFolded chat;
  final Widget text;

  /// What the server found at the first link.
  final Widget? preview;
  final ValueChanged<LinkedPicture> onOpen;

  /// Asks what to do with a link, and loads the picture there when the reader
  /// picks that.
  final void Function(ChatLink link, String text, VoidCallback? onLoad) onLink;

  @override
  Widget build(BuildContext context) {
    final pictures = picturesOf(message, parsed, media, chat);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        if (!_areAllOf(pictures)) text,
        if (pictures case [final picture])
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _build(picture, PictureShape.large),
          )
        else if (pictures.isNotEmpty)
          _buildTiles(context, pictures),
        if (!pictures.any((it) => it.link.address == _previewed)) ?preview,
      ],
    );
  }

  String? get _previewed => switch (parsed.firstLink) {
    final address? => ChatLink.parse(address)?.address,
    null => null,
  };

  /// Whether [pictures] show all that the message says.
  bool _areAllOf(List<LinkedPicture> pictures) {
    if (message.kind is MessageKindCtcp || !parsed.isOnlyLinks) return false;
    final shown = {for (final picture in pictures) picture.link.address};
    return parsed.links.entries.every((entry) {
      final MapEntry(key: target, value: text) = entry;
      return shown.contains(ChatLink.parse(target.value)?.address) &&
          (target.kind == TargetKind.picture ||
              text == ChatLink.labelOf(target.value));
    });
  }

  Widget _buildTiles(BuildContext context, List<LinkedPicture> pictures) {
    final more = pictures.length - _mostTiles;
    return Wrap(
      spacing: _gap,
      runSpacing: _gap,
      children: [
        for (final (index, picture) in pictures.take(_mostTiles).indexed)
          if (index == _mostTiles - 1 && more > 0)
            Stack(
              children: [
                _build(picture, PictureShape.tile),
                Positioned.fill(child: _More(more)),
              ],
            )
          else
            _build(picture, PictureShape.tile),
      ],
    );
  }

  Widget _build(LinkedPicture picture, PictureShape shape) {
    final LinkedPicture(:link, :allowed, :text) = picture;
    return ChatPicture(
      // One that failed starts over when the reader asks again.
      key: ValueKey((link.address, allowed.tries)),
      url: allowed.url,
      gate: media.gate,
      shape: shape,
      text: text,
      onOpen: () => onOpen(picture),
      onFailed: (movedTo) => onLink(
        movedTo ?? link,
        text,
        media.loaderOf(chat, link, movedTo: movedTo),
      ),
    );
  }
}

/// How many pictures the last tile stands for beside its own.
class _More extends StatelessWidget {
  const new(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
      ),
      child: Center(
        child: Text(
          '+$count',
          semanticsLabel: L10n.of(context).mediaMore(count),
          style: Theme.of(context).textTheme.titleLarge!
              .copyWith(color: Colors.white),
        ),
      ),
    ),
  );
}
