import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/features/media/viewer/media_actions.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

enum PictureShape {
  /// As wide as the picture asks for.
  large(180),
  tile(116);

  new(this.height);

  /// The same before and after the picture is here, so that it never moves what
  /// is above or below.
  final double height;

  double get leastWidth => this == large ? 96 : height;
}

/// The box a picture of [natural] size gets, and how large it is drawn there. A
/// small one keeps its size, and a large one fills the box.
({Size box, Size picture}) pictureLayout(Size? natural, PictureShape shape) {
  final PictureShape(:height, :leastWidth) = shape;
  if (shape == PictureShape.tile) {
    return (box: Size.square(height), picture: Size.square(height));
  }
  if (natural == null) {
    final box = Size(height * 4 / 3, height);
    return (box: box, picture: box);
  }
  final isSmall = natural.height < height;
  final width = isSmall ? natural.width : height * natural.aspectRatio;
  final box = Size(max(leastWidth, width), height);
  return (box: box, picture: isSmall ? natural : box);
}

/// The picture at [url], as small as a chat shows it.
GatedImage chatImageOf(
  TrustedUrl url,
  Gate gate,
  PictureShape shape, {
  required double density,
}) => GatedImage(
  url,
  gate: gate,
  longestSide: (shape.height * 4 * density).round(),
  covering: Size(shape.leastWidth, shape.height) * density,
);

/// One picture in a chat. It loads while it is near the screen.
class ChatPicture extends StatelessWidget {
  const new({
    required this.url,
    required this.gate,
    required this.shape,
    required this.text,
    required this.name,
    required this.onOpen,
    required this.onFailed,
    this.asFile,
    super.key,
  });

  final TrustedUrl url;
  final Gate gate;
  final PictureShape shape;

  /// What the message calls it.
  final String text;

  /// What its address calls the file.
  final String name;
  final VoidCallback onOpen;

  /// A tap on a picture that did not load, with where its address leads when
  /// that is why.
  final ValueChanged<ChatLink?> onFailed;

  /// Stands here when the file is no picture that we know.
  final Widget? asFile;

  @override
  Widget build(BuildContext context) {
    final density = MediaQuery.devicePixelRatioOf(context);
    // The builders below run in this order each time the picture changes.
    var isHere = false;
    return Image(
      image: chatImageOf(url, gate, shape, density: density),
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      frameBuilder: (_, picture, frame, _) {
        isHere = frame != null;
        return picture;
      },
      loadingBuilder: (context, picture, progress) => _Box(
        size: gate.sizeOf(url),
        shape: shape,
        label: text,
        onTap: onOpen,
        child: isHere ? picture : LoadingPicture(progress),
      ),
      errorBuilder: (context, error, _) {
        if ((error, asFile) case (
          GateException(failure: .wrongType),
          final file?,
        )) {
          return file;
        }
        // We have the file, and another app may show it.
        final isTooLarge = gate.sizeOf(url) != null;
        final reason = whyNoPicture(error, L10n.of(context));
        final isTile = shape == PictureShape.tile;
        final box = _Box(
          size: null,
          shape: shape,
          label: '$reason, $text',
          onTap: isTooLarge
              ? onOpen
              : () => onFailed(error is GateException ? error.movedTo : null),
          child: _Failed(reason, text, isTile: isTile, hasButtons: isTooLarge),
        );
        if (!isTooLarge || isTile) return box;
        return Stack(
          alignment: Alignment.bottomCenter,
          children: [
            box,
            MediaActions(url, name: name, gate: gate, isPicture: false),
          ],
        );
      },
    );
  }
}

/// What to say in place of a picture that failed with [error].
String whyNoPicture(Object error, L10n l10n) => switch (error) {
  GateException(failure: GateFailure.noFile) => l10n.mediaExpired,
  GateException(failure: GateFailure.tooLarge) => l10n.mediaTooLarge,
  GateException(failure: GateFailure.altered) => l10n.mediaAltered,
  _ => l10n.mediaNotLoaded,
};

class _Box extends StatelessWidget {
  const new({
    required this.size,
    required this.shape,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final Size? size;
  final PictureShape shape;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final (:box, :picture) = pictureLayout(size, shape);
    return Semantics(
      container: true,
      button: true,
      image: true,
      label: label,
      child: SizedBox.fromSize(
        size: box,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(ObbyRadius.control),
          child: Material(
            color: ObbyColors.of(context).pane,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // One that is wider than the room gets smaller as a whole.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox.fromSize(size: picture, child: child),
                ),
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: onTap),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tells how much of a picture is here, once that takes a while.
class LoadingPicture extends StatelessWidget {
  const new(this.progress, {super.key});

  final ImageChunkEvent? progress;

  @override
  Widget build(BuildContext context) => AfterWait(
    wait: const Duration(milliseconds: 500),
    child: Center(
      child: CircularProgressIndicator(
        value: switch (progress) {
          ImageChunkEvent(
            :final cumulativeBytesLoaded,
            :final expectedTotalBytes?,
          ) =>
            cumulativeBytesLoaded / expectedTotalBytes,
          _ => null,
        },
      ),
    ),
  );
}

class _Failed extends StatelessWidget {
  const new(
    this.reason,
    this.text, {
    required this.isTile,
    required this.hasButtons,
  });

  final String reason;
  final String text;
  final bool isTile;

  /// Whether buttons lie over the lower edge.
  final bool hasButtons;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!;
    final icon = Icon(
      Icons.broken_image_outlined,
      color: ObbyColors.of(context).muted,
    );
    if (isTile) return Center(child: icon);
    return ExcludeSemantics(
      child: Padding(
        padding: hasButtons
            ? const EdgeInsets.fromLTRB(12, 8, 12, 48)
            : const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 4,
          children: [
            if (!hasButtons) icon,
            Text(
              reason,
              maxLines: hasButtons ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: style,
            ),
            if (!hasButtons)
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: ObbyColors.of(context).link),
              ),
          ],
        ),
      ),
    );
  }
}

/// A picture beside something else, like the image of a link preview or an
/// emoji. It fills the box it gets, which stays as it is without the picture.
class SmallPicture extends StatelessWidget {
  const new(
    this.url, {
    required this.gate,
    required this.side,
    this.fit = BoxFit.cover,
    this.fallback = const SizedBox.expand(),
    super.key,
  });

  final TrustedUrl url;
  final Gate gate;

  /// The size of the box, at most.
  final double side;
  final BoxFit fit;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final pixels = side * MediaQuery.devicePixelRatioOf(context);
    return AspectRatio(
      aspectRatio: 1,
      child: Image(
        image: GatedImage(
          url,
          gate: gate,
          longestSide: (pixels * 4).round(),
          covering: Size.square(pixels),
        ),
        fit: fit,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
