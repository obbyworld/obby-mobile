import 'dart:math';

import 'package:material_ui/material_ui.dart';

const _enoughContrast = 4.5;
const _mostRemembered = 512;

final _readable = <(Color, Color), Color>{};

double contrastOf(Color a, Color b) {
  final lights = [a.computeLuminance(), b.computeLuminance()];
  return (lights.reduce(max) + 0.05) / (lights.reduce(min) + 0.05);
}

final _hexColor = RegExp(r'^#?([0-9a-fA-F]{6})$');

/// The colour a person chose, or null when [text] is none.
Color? chosenColor(String? text) =>
    switch (_hexColor.firstMatch(text ?? '')?[1]) {
      final hex? => Color(0xFF000000 | int.parse(hex, radix: 16)),
      null => null,
    };

/// [ink] made as much lighter or darker as it takes to read it on [surface].
Color readableOn(Color ink, Color surface) {
  if (_readable.length >= _mostRemembered) _readable.clear();
  return _readable.putIfAbsent((ink, surface), () => _adjust(ink, surface));
}

Color _adjust(Color ink, Color surface) {
  if (contrastOf(ink, surface) >= _enoughContrast) return ink;
  final hue = HSLColor.fromColor(ink);
  final isOnDark =
      contrastOf(Colors.white, surface) > contrastOf(Colors.black, surface);
  var tooClose = hue.lightness;
  var readable = isOnDark ? 1.0 : 0.0;
  for (var step = 0; step < 8; step++) {
    final middle = (tooClose + readable) / 2;
    final color = hue.withLightness(middle).toColor();
    if (contrastOf(color, surface) >= _enoughContrast) {
      readable = middle;
    } else {
      tooClose = middle;
    }
  }
  return hue.withLightness(readable).toColor();
}
