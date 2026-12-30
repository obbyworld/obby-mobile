import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

double _contrast(Color a, Color b) {
  final lights = [a.computeLuminance(), b.computeLuminance()];
  return (lights.reduce(max) + 0.05) / (lights.reduce(min) + 0.05);
}

void main() {
  for (final (name, colors) in [
    ('dark', ObbyColors.dark),
    ('light', ObbyColors.light),
  ]) {
    test('$name text is readable on every surface', () {
      for (final surface in colors.surfaces) {
        for (final ink in colors.inks) {
          expect(
            _contrast(ink, surface),
            greaterThanOrEqualTo(4.5),
            reason: '$ink on $surface',
          );
        }
      }
      for (final identity in ObbyColors.identity) {
        expect(
          _contrast(ObbyColors.onIdentity, identity),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(
        _contrast(colors.onAccent, colors.accent),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('$name rows and tiles stand out from what is behind them', () {
      for (final surface in [colors.rail, colors.pane, colors.chat]) {
        expect(
          _contrast(colors.raised, surface),
          greaterThanOrEqualTo(1.15),
          reason: '$surface',
        );
      }
    });
  }
}
