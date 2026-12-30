import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/run_style.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/theme/readable_color.dart';

const _emojiHeight = 1.25;
const _pictureSize = 150.0;

// Without these, a right-to-left message puts the parts of an address in
// another order.
const _startOfLink = TextSpan(text: '\u2066');
const _endOfLink = TextSpan(text: '\u2069');

/// Draws the emoji with a name or the picture at an address, or returns null to
/// leave it as text. It decides whether the address may load.
typedef PictureBuilder = Widget? Function(BuildContext context, String value);

/// Turns the pieces of a message into spans.
class PieceSpans {
  const new({
    required this.context,
    required this.colors,
    required this.recognizerOf,
    required this.onLink,
    required this.channelAction,
    required this.emoji,
    required this.pictures,
  });

  final BuildContext context;
  final ObbyColors colors;

  /// The same target gets the same recognizer, so a rebuild between touching
  /// and letting go does not lose the tap.
  final TapGestureRecognizer Function(PieceTarget target) recognizerOf;
  final void Function(String address, String shownText) onLink;
  final VoidCallback? Function(String channel)? channelAction;
  final PictureBuilder? emoji;
  final PictureBuilder? pictures;

  TextSpan build(List<Piece> pieces, TextStyle base) {
    final shownTexts = <PieceTarget, String>{};
    for (final Piece(:target, :text) in pieces) {
      if (target == null) continue;
      shownTexts[target] = (shownTexts[target] ?? '') + text;
    }
    return TextSpan(
      style: base,
      children: [
        for (final (index, piece) in pieces.indexed) ...[
          if (_isLink(piece) &&
              (index == 0 || pieces[index - 1].target != piece.target))
            _startOfLink,
          _spanOf(piece, base, shownTexts[piece.target] ?? piece.text),
          if (_isLink(piece) &&
              pieces.elementAtOrNull(index + 1)?.target != piece.target)
            _endOfLink,
        ],
      ],
    );
  }

  static bool _isLink(Piece piece) =>
      piece.target?.kind == TargetKind.link ||
      piece.target?.kind == TargetKind.picture;

  /// A link of several styles is several pieces, and [shownText] is all of it.
  InlineSpan _spanOf(Piece piece, TextStyle base, String shownText) {
    final target = piece.target;
    return switch (target?.kind) {
      null => _text(piece, base),
      TargetKind.link => _link(piece, target!, base, shownText),
      TargetKind.picture => _picture(piece, target!, base),
      TargetKind.emoji => _emoji(piece, target!, base),
      TargetKind.channel => _channel(piece, target!, base),
      TargetKind.name => _text(
        piece,
        base.copyWith(fontWeight: FontWeight.w600),
        ink: colors.mention,
      ),
      TargetKind.code => TextSpan(
        text: piece.text,
        style: base.mono.copyWith(backgroundColor: colors.raised),
      ),
    };
  }

  TextSpan _text(
    Piece piece,
    TextStyle base, {
    Color? ink,
    VoidCallback? onTap,
  }) {
    final target = piece.target;
    return TextSpan(
      text: piece.text,
      style: textStyleOf(
        piece.style,
        base,
        colors,
        surface: colors.chat,
        ink: ink,
      ),
      recognizer: onTap == null || target == null
          ? null
          : (recognizerOf(target)..onTap = onTap),
    );
  }

  TextSpan _link(
    Piece piece,
    PieceTarget target,
    TextStyle base,
    String shownText,
  ) => _text(
    piece,
    base,
    ink: colors.link,
    onTap: () => onLink(target.value, shownText),
  );

  InlineSpan _channel(Piece piece, PieceTarget target, TextStyle base) {
    final action = channelAction?.call(target.value);
    return action == null
        ? _text(piece, base)
        : _text(piece, base, ink: colors.accent, onTap: action);
  }

  InlineSpan _picture(Piece piece, PieceTarget target, TextStyle base) {
    final picture = pictures?.call(context, target.value);
    if (picture == null) return _link(piece, target, base, piece.text);
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Semantics(
        image: true,
        label: piece.text,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: _pictureSize,
            maxHeight: _pictureSize,
          ),
          child: picture,
        ),
      ),
    );
  }

  InlineSpan _emoji(Piece piece, PieceTarget target, TextStyle base) {
    final picture = emoji?.call(context, target.value);
    if (picture == null) return _text(piece, base);
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Semantics(
        image: true,
        label: piece.text,
        child: SizedBox(height: base.fontSize! * _emojiHeight, child: picture),
      ),
    );
  }
}

/// How a text in [style] looks on [surface]. An [ink] replaces the colour that
/// the sender picked.
TextStyle textStyleOf(
  RunStyle style,
  TextStyle base,
  ObbyColors colors, {
  required Color surface,
  Color? ink,
}) {
  var senderInk = style.ink;
  var fill = style.fill;
  if (style.reverse) {
    (senderInk, fill) = (fill ?? surface, senderInk ?? colors.text);
  }
  final shown = ink ?? senderInk ?? (fill == null ? null : colors.text);
  final color = shown == null ? null : readableOn(shown, fill ?? surface);
  return (style.mono ? base.mono : base).copyWith(
    color: color,
    decorationColor: color,
    backgroundColor: fill,
    fontWeight: style.bold ? FontWeight.w700 : null,
    fontStyle: style.italic ? FontStyle.italic : null,
    decoration: TextDecoration.combine([
      if (style.underline || ink == colors.link) TextDecoration.underline,
      if (style.strike) TextDecoration.lineThrough,
    ]),
  );
}
