import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// What the reader can do about a sound or video that did not load.
typedef PlayAgain = ({
  VoidCallback play,

  /// Loads a file that is too large to load by itself.
  VoidCallback? loadLarge,

  /// Asks what to do with the link, or with where it leads now.
  ValueChanged<ChatLink?> askAboutLink,
});

const int _megabyte = 1024 * 1024;

/// Says why [playable] does not play, with the one thing that helps.
class PlayProblem extends StatelessWidget {
  const new(this.state, this.playable, this.again, {super.key});

  final PlayState state;
  final Playable playable;
  final PlayAgain again;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final (reason, action, onAction) = switch (state) {
      PlayLoading() || PlayReady() => ('', '', null),
      PlayRefused(:final file) => (
        l10n.mediaCannotPlay,
        l10n.mediaOpenElsewhere,
        () => _openElsewhere(context, file),
      ),
      PlayNotLoaded(:final reason) => switch (reason) {
        GateException(failure: .tooLarge, :final bytes?)
            when again.loadLarge != null =>
          (
            l10n.mediaFileTooLarge,
            l10n.mediaLoadLarge((bytes / _megabyte).ceil()),
            again.loadLarge,
          ),
        GateException(failure: .tooLarge) when playable.media.file != null => (
          l10n.mediaFileTooLarge,
          '',
          null,
        ),
        GateException(failure: .tooLarge) => (
          l10n.mediaFileTooLarge,
          l10n.linkOpen,
          () => again.askAboutLink(null),
        ),
        GateException(:final movedTo?) => (
          l10n.mediaFileNotLoaded,
          l10n.linkOpen,
          () => again.askAboutLink(movedTo),
        ),
        GateException(:final failure) => (
          switch (failure) {
            .noFile => l10n.mediaFileExpired,
            .altered => l10n.mediaAltered,
            _ => l10n.mediaFileNotLoaded,
          },
          l10n.chatTryAgain,
          again.play,
        ),
      },
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(12, 8, 12, onAction == null ? 8 : 0),
          child: Text(reason, style: Theme.of(context).textTheme.bodySmall),
        ),
        if (onAction != null)
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: onAction,
            child: Text(action),
          ),
      ],
    );
  }

  void _openElsewhere(BuildContext context, GatedFile file) {
    final box = context.findRenderObject()! as RenderBox;
    unawaited(
      shareFile(
        file,
        playable.fileName,
        from: box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }
}
