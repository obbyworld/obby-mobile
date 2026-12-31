import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/file_row.dart';
import 'package:obby_mobile/features/media/player/full_screen_video.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/player_sight.dart';
import 'package:obby_mobile/features/media/player/sound_row.dart';
import 'package:obby_mobile/features/media/player/video_box.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const _gap = 4.0;
const _mostTiles = 4;

/// A picture, a sound or a video that a message links to.
typedef LinkedMedia = ({
  WebLink link,

  /// Set when what is there is encrypted for us.
  EncryptedFile? file,

  /// What it is as far as the message says.
  MediaKind kind,
  String text,
  AllowedMedia allowed,
  ChatMessage message,
});

/// What the message calls [media], or null when that is a name that only its
/// host made.
String? calledIn(LinkedMedia media) {
  final LinkedMedia(:text, :fileName) = media;
  return isNameOfHost(fileName) && text.contains(fileName) ? null : text;
}

extension MediaName on LinkedMedia {
  /// What the sender calls the file. It can be empty.
  String get fileName => file?.name ?? link.fileName;
  bool get isVoiceMessage => isVoiceMessageName(fileName);
}

/// What [message] shows or plays in [chat], each address once.
List<LinkedMedia> mediaIn(
  ChatMessage message,
  ParsedMessage parsed,
  ServerMedia media,
  CaseFolded chat,
) {
  if (message.redacted != null) return const [];
  if (message.encryption case MessageEncryptionFile(:final file)) {
    final link = ChatLink.parse(file.url);
    if (link is! WebLink) return const [];
    final allowed = media.mediaAt(chat, link, file: file);
    return [
      if (allowed != null)
        (
          link: link,
          file: file,
          kind: kindOf(file),
          text: shownName(file.name),
          allowed: allowed,
          message: message,
        ),
    ];
  }
  if (message.encryption != null) return const [];
  final found = <String, LinkedMedia>{};
  for (final MapEntry(key: target, value: text) in parsed.links.entries) {
    final link = ChatLink.parse(target.value);
    if (link is! WebLink) continue;
    final kind =
        link.namedKind ??
        (target.kind == TargetKind.picture ? MediaKind.image : null);
    final allowed = kind == null ? null : media.mediaAt(chat, link);
    if (allowed == null) continue;
    found[link.address] ??= (
      link: link,
      file: null,
      kind: kind!,
      text: text,
      allowed: allowed,
      message: message,
    );
  }
  return [...found.values];
}

/// A message with what it links to below its [text], which leaves out the links
/// at its end that are shown.
class MessageMedia extends StatelessWidget {
  const new({
    required this.message,
    required this.parsed,
    required this.media,
    required this.player,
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
  final MediaPlayer player;
  final CaseFolded chat;
  final Widget Function(ParsedMessage said) text;

  /// What the server found at the first link.
  final Widget? preview;
  final ValueChanged<LinkedMedia> onOpen;

  /// Asks what to do with a link, and loads what is there when the reader
  /// picks that.
  final void Function(ChatLink link, String text, VoidCallback? onLoad) onLink;

  @override
  Widget build(BuildContext context) {
    final found = mediaIn(message, parsed, media, chat);
    if (message.encryption case MessageEncryptionFile(:final file)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: _gap,
        children: [
          if (message.text.isNotEmpty) text(parsed),
          _buildFile(context, file, found.firstOrNull),
        ],
      );
    }
    final pictures = [
      for (final it in found)
        if (it.kind == MediaKind.image) it,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        if (_without(found).blocks.isNotEmpty)
          ListenableBuilder(
            listenable: player,
            builder: (_, _) => text(_without(found.whereNot(_hasFailed))),
          ),
        if (pictures case [final picture])
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _build(context, picture, PictureShape.large),
          )
        else if (pictures.isNotEmpty)
          _buildTiles(context, pictures),
        for (final it in found)
          if (it.kind != MediaKind.image)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                container: true,
                label: calledIn(it),
                child: _buildPlayer(context, it),
              ),
            ),
        if (!found.any((it) => it.link.address == _previewed)) ?preview,
      ],
    );
  }

  Widget _buildFile(
    BuildContext context,
    EncryptedFile file,
    LinkedMedia? found,
  ) {
    if (found == null) {
      final link = ChatLink.parse(file.url);
      return FileElsewhere(
        file,
        link,
        onLoad: link == null ? null : media.loaderOf(chat, link, file: file),
      );
    }
    return switch (found.kind) {
      .image => _build(context, found, PictureShape.large),
      .audio || .video => _buildPlayer(context, found),
      .document || .data => _buildRow(file, found),
    };
  }

  Widget _buildRow(EncryptedFile file, LinkedMedia it) {
    final LinkedMedia(:link, :text, :allowed) = it;
    return FileRow(
      file,
      allowed.url.asFile,
      // Another file does not take over what this one is doing.
      key: ValueKey(allowed.url),
      gate: media.gate,
      onMoved: (movedTo) => onLink(
        movedTo,
        text,
        media.loaderOf(chat, link, file: file, movedTo: movedTo),
      ),
    );
  }

  String? get _previewed => switch (parsed.firstLink) {
    final address? => ChatLink.parse(address)?.address,
    null => null,
  };

  /// What the message says beside the addresses of [shown] at its end. An
  /// action always says something.
  ParsedMessage _without(Iterable<LinkedMedia> shown) {
    final addresses = {for (final it in shown) it.link.address};
    final said = parsed.withoutLastLinks(
      (target) =>
          addresses.contains(ChatLink.parse(target.value)?.address) &&
          (target.kind == TargetKind.picture ||
              parsed.links[target] == ChatLink.labelOf(target.value)),
    );
    return said.blocks.isEmpty && message.kind is MessageKindCtcp
        ? parsed
        : said;
  }

  /// A picture that failed names its link itself.
  bool _hasFailed(LinkedMedia it) =>
      it.kind != MediaKind.image &&
      switch (player.stateOf(_playableOf(it))) {
        PlayNotLoaded() || PlayRefused() => true,
        PlayLoading() || PlayReady() || null => false,
      };

  Widget _buildTiles(BuildContext context, List<LinkedMedia> pictures) {
    final more = pictures.length - _mostTiles;
    return Wrap(
      spacing: _gap,
      runSpacing: _gap,
      children: [
        for (final (index, picture) in pictures.take(_mostTiles).indexed)
          if (index == _mostTiles - 1 && more > 0)
            Stack(
              children: [
                _build(context, picture, PictureShape.tile),
                Positioned.fill(child: _More(more)),
              ],
            )
          else
            _build(context, picture, PictureShape.tile),
      ],
    );
  }

  Playable _playableOf(LinkedMedia it) =>
      Playable(it, gate: media.gate, server: media.server, chat: chat);

  Widget _buildPlayer(BuildContext context, LinkedMedia it) {
    final playable = _playableOf(it);
    final LinkedMedia(:link, :file, :text, :allowed) = it;
    void play() => unawaited(player.play(playable));
    final again = (
      play: play,
      loadLarge: file != null || allowed.url.isGranted
          ? null
          : () {
              media.loaderOf(chat, link)?.call();
              if (media.mediaAt(chat, link) case final allowed?) {
                final large = (
                  link: link,
                  file: file,
                  kind: it.kind,
                  text: text,
                  allowed: allowed,
                  message: message,
                );
                unawaited(player.play(_playableOf(large)));
              }
            },
      askAboutLink: (ChatLink? movedTo) {
        final load = media.loaderOf(chat, link, file: file, movedTo: movedTo);
        onLink(
          movedTo ?? link,
          text,
          load == null
              ? null
              : () {
                  player.stop();
                  load();
                },
        );
      },
    );
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final state = player.stateOf(playable);
        final view = playable.isVideo
            ? VideoBox(
                playable,
                state,
                player: player,
                again: again,
                onFullScreen: () =>
                    unawaited(showFullScreenVideo(context, player)),
              )
            : SoundRow(playable, state, player: player, again: again);
        return state == null
            ? view
            : PlayerSight(playable, player: player, child: view);
      },
    );
  }

  Widget _build(BuildContext context, LinkedMedia picture, PictureShape shape) {
    final LinkedMedia(:link, :file, :allowed, :text) = picture;
    return ChatPicture(
      // One that failed starts over when the reader asks again.
      key: ValueKey((link.address, allowed.tries)),
      url: allowed.url,
      gate: media.gate,
      shape: shape,
      text: calledIn(picture) ?? L10n.of(context).mediaImage,
      name: picture.fileName,
      asFile: file == null ? null : _buildRow(file, picture),
      onOpen: () => onOpen(picture),
      onFailed: (movedTo) {
        final load = media.loaderOf(chat, link, file: file, movedTo: movedTo);
        // Nobody else can open what is at the address of an encrypted file.
        file != null && movedTo == null
            ? load?.call()
            : onLink(movedTo ?? link, text, load);
      },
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
