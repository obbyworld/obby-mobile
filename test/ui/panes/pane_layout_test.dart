import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';

PaneLayout _layout(
  Size size, {
  double text = 1,
  bool hasSide = true,
  Rect? hinge,
  TextDirection direction = TextDirection.ltr,
}) => PaneLayout.of(
  MediaQueryData(
    size: size,
    textScaler: TextScaler.linear(text),
    displayFeatures: [
      if (hinge != null)
        DisplayFeature(
          bounds: hinge,
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureHalfOpened,
        ),
    ],
  ),
  direction: direction,
  hasSide: hasSide,
  listWidth: PaneLayout.minListWidth,
);

typedef _Shape = ({
  bool compact,
  bool listDocked,
  bool sideDocked,
  bool swipes,
});

_Shape _shape(PaneLayout layout) => (
  compact: layout.compact,
  listDocked: layout.listDocked,
  sideDocked: layout.sideDocked,
  swipes: layout.canSwipe,
);

const _Shape _onePane = (
  compact: true,
  listDocked: false,
  sideDocked: false,
  swipes: true,
);
const _Shape _slidingList = (
  compact: false,
  listDocked: false,
  sideDocked: false,
  swipes: true,
);
const _Shape _dockedList = (
  compact: false,
  listDocked: true,
  sideDocked: false,
  swipes: true,
);
const _Shape _wide = (
  compact: false,
  listDocked: true,
  sideDocked: false,
  swipes: false,
);
const _Shape _allDocked = (
  compact: false,
  listDocked: true,
  sideDocked: true,
  swipes: false,
);

void main() {
  for (final (size, text, shape) in const [
    (Size(320, 640), 1.0, _onePane),
    (Size(390, 844), 1.0, _onePane),
    (Size(844, 390), 1.0, _onePane),
    (Size(673, 841), 1.0, _slidingList),
    (Size(720, 900), 1.0, _dockedList),
    (Size(840, 1000), 1.0, _wide),
    (Size(1280, 800), 1.0, _allDocked),
    (Size(840, 1000), 2.0, _onePane),
    (Size(1280, 800), 2.0, _slidingList),
  ]) {
    test('$size at ${text}x text', () {
      expect(_shape(_layout(size, text: text)), shape);
    });
  }

  test('a chat without a side pane keeps the whole width', () {
    final layout = _layout(const Size(1280, 800), hasSide: false);
    expect(layout.sideDocked, isFalse);
    expect(layout.chatWidth, 1280 - layout.listWidth);
    expect(layout.clamp(2), 1);
  });

  test('a fold that splits the window separates the list from the chat', () {
    final layout = _layout(
      const Size(673, 841),
      hinge: const Rect.fromLTWH(330, 0, 13, 841),
    );
    expect(_shape(layout), _dockedList);
    expect(layout.listWidth, 330);
    expect(layout.chatStart, 343);
    expect(layout.chatWidth, 330);
    expect(layout.canResizeList, isFalse);
  });

  test('a fold is mirrored for right-to-left text', () {
    final layout = _layout(
      const Size(1000, 800),
      hinge: const Rect.fromLTWH(400, 0, 20, 800),
      direction: TextDirection.rtl,
    );
    expect(layout.listWidth, 580);
    expect(layout.chatStart, 600);
  });

  test('a fold across the window splits nothing', () {
    final layout = _layout(
      const Size(673, 841),
      hinge: const Rect.fromLTWH(0, 420, 673, 0),
    );
    expect(_shape(layout), _slidingList);
  });

  test('distance and position agree across panes of different widths', () {
    final layout = _layout(const Size(673, 841));
    expect(layout.listWidth, isNot(layout.sideWidth));
    final reached = layout.shift(0.5, layout.listWidth / 2 + 32);
    expect(reached, closeTo(1 + 32 / layout.sideWidth, 1e-9));
    expect(
      layout.shift(reached, -layout.listWidth / 2 - 32),
      closeTo(.5, 1e-9),
    );
  });

  test('a sliding pane leaves a strip of the chat to tap', () {
    for (final text in [1.0, 1.1]) {
      final layout = _layout(const Size(673, 841), text: text);
      expect(layout.listWidth, lessThanOrEqualTo(673 - 56));
    }
  });

  group('a released pane', () {
    for (final (position, origin, velocity, target) in const [
      (0.4, Pane.list, 0.0, Pane.list),
      (0.6, Pane.list, 0.0, Pane.chat),
      (0.1, Pane.list, 301.0, Pane.chat),
      (0.1, Pane.list, 299.0, Pane.list),
      (0.8, Pane.list, -51.0, Pane.list),
      (0.8, Pane.list, -49.0, Pane.chat),
      (0.2, Pane.chat, 51.0, Pane.chat),
      (0.2, Pane.chat, 0.0, Pane.list),
      (0.9, Pane.chat, -400.0, Pane.list),
      (1.8, Pane.chat, -60.0, Pane.chat),
      (1.2, Pane.list, 0.0, Pane.chat),
      (1.2, Pane.list, 400.0, Pane.side),
      (1.0, Pane.list, 900.0, Pane.chat),
    ]) {
      test('at $position from ${origin.name} at $velocity', () {
        expect(
          settledPane(position: position, origin: origin, velocity: velocity),
          target,
        );
      });
    }
  });
}
