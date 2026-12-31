import 'package:flutter/widgets.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';

final _letter = RegExp(r'\p{L}', unicode: true);
final _rightToLeft = RegExp(
  r'[\u{590}-\u{8ff}\u{fb1d}-\u{fdff}\u{fe70}-\u{fefc}'
  r'\u{10800}-\u{10fff}\u{1e800}-\u{1efff}]',
  unicode: true,
);

/// The direction of the first letter, or null when there is none.
TextDirection? directionOf(List<Piece> pieces) {
  for (final piece in pieces) {
    final direction = directionOfText(piece.text);
    if (direction != null) return direction;
  }
  return null;
}

TextDirection? directionOfText(String text) {
  final letter = _letter.firstMatch(text);
  if (letter == null) return null;
  return _rightToLeft.hasMatch(letter[0]!)
      ? TextDirection.rtl
      : TextDirection.ltr;
}

/// Where lines start on this screen, for a text that reads the other way.
TextAlign sideOf(BuildContext context) => switch (Directionality.of(context)) {
  TextDirection.ltr => TextAlign.left,
  TextDirection.rtl => TextAlign.right,
};
