import 'dart:math' as math;

import 'package:flutter/widgets.dart';

enum Pane { list, chat, side }

const _mediumFrom = 600.0;
const _dockedListFrom = 720.0;
const _expandedFrom = 840.0;
const _dockedSideFrom = 1200.0;
const _shortBelow = 480.0;

const _mediumListWidth = 320.0;
const _slidingListWidth = 352.0;
const _dockedSideWidth = 280.0;
const _slidingSideWidth = 320.0;
const _minHalfWidth = 280.0;

/// The part of the chat that stays visible, and tappable, beside a pane that
/// slides over it.
const _uncoveredChat = 56.0;

/// Text at 200 % needs about the room of a window half as wide, so widths are
/// compared after dividing by the text scale.
double textScaleOf(MediaQueryData media) =>
    math.max(1, media.textScaler.scale(16) / 16);

/// Whether the window shows one pane at a time.
bool isCompact(MediaQueryData media) =>
    media.size.width / textScaleOf(media) < _mediumFrom ||
    media.size.height < _shortBelow;

/// Where each pane sits, for every value of the pager's position.
///
/// The position counts panes: 0 shows the list, 1 the chat, 2 the side pane.
/// Distances are measured from the reading start, so a right-to-left window is
/// the mirror image.
@immutable
class PaneLayout {
  const new _({
    required this.width,
    required this.listWidth,
    required this.sideWidth,
    this.chatStart = 0,
    this.compact = false,
    this.listDocked = false,
    this.sideDocked = false,
    this.hasSide = false,
    this.canSwipe = true,
    this.canResizeList = false,
  });

  factory of(
    MediaQueryData media, {
    required TextDirection direction,
    required bool hasSide,
    double listWidth = minListWidth,
  }) {
    final width = media.size.width;
    final insets = _directional(media.viewPadding, direction);
    if (isCompact(media)) {
      return PaneLayout._(
        width: width,
        listWidth: width,
        sideWidth: width,
        compact: true,
        hasSide: hasSide,
      );
    }
    final scale = textScaleOf(media);
    final room = width / scale;
    final hinge = _hinge(media, direction);
    final listDocked = hinge != null || room >= _dockedListFrom;
    final sideDocked = hasSide && room >= _dockedSideFrom;
    final expanded = room >= _expandedFrom;

    double fit(double wanted, double inset) =>
        math.min(wanted * scale + inset, width - _uncoveredChat);
    final list =
        hinge?.start ??
        fit(switch ((listDocked, expanded)) {
          (true, true) => listWidth.clamp(minListWidth, maxListWidth),
          (true, false) => _mediumListWidth,
          (false, _) => _slidingListWidth,
        }, insets.start);
    return PaneLayout._(
      width: width,
      listWidth: list,
      sideWidth: fit(
        sideDocked ? _dockedSideWidth : _slidingSideWidth,
        insets.end,
      ),
      chatStart: listDocked ? hinge?.end ?? list : 0,
      listDocked: listDocked,
      sideDocked: sideDocked,
      hasSide: hasSide,
      canSwipe: !expanded,
      canResizeList: expanded && hinge == null,
    );
  }

  static const minListWidth = 352.0;
  static const maxListWidth = 432.0;

  final double width;
  final double listWidth;
  final double sideWidth;
  final double chatStart;

  /// One pane at a time, side by side, so the chat moves with the others.
  final bool compact;
  final bool listDocked;
  final bool sideDocked;
  final bool hasSide;
  final bool canSwipe;
  final bool canResizeList;

  double get chatWidth => width - chatStart - (sideDocked ? sideWidth : 0);

  int get _first => listDocked ? 1 : 0;
  int get _last => hasSide && !sideDocked ? 2 : 1;

  double clamp(double position) =>
      position.clamp(_first.toDouble(), _last.toDouble());

  /// The pane that answers touch and focus when [wanted] is asked for. A docked
  /// pane never needs to be brought in, so the chat stands for it.
  Pane frontFor(Pane wanted) => Pane.values[wanted.index.clamp(_first, _last)];

  Pane? behind(Pane wanted) {
    final front = frontFor(wanted).index;
    return front > _first ? Pane.values[front - 1] : null;
  }

  bool isReachable(Pane pane, {required Pane front}) => switch (pane) {
    Pane.list when listDocked => true,
    Pane.side when sideDocked => true,
    _ => pane == front,
  };

  /// How far the finger travels between the two panes around [position].
  double travelAt(double position) => position < 1 ? listWidth : sideWidth;

  /// The position after the panes moved [distance] towards the side pane.
  double shift(double position, double distance) {
    double toPixels(double position) =>
        (position - 1) * (position < 1 ? listWidth : sideWidth);
    final pixels = toPixels(position) + distance;
    return 1 + pixels / (pixels < 0 ? listWidth : sideWidth);
  }

  double startOf(Pane pane, double position) => switch (pane) {
    Pane.list => listDocked ? 0 : -listWidth * math.min(1, position),
    Pane.chat => compact ? width * (1 - position) : chatStart,
    Pane.side =>
      width - (sideDocked ? sideWidth : sideWidth * math.max(0, position - 1)),
  };

  double widthOf(Pane pane) => switch (pane) {
    Pane.list => listWidth,
    Pane.chat => chatWidth,
    Pane.side => sideWidth,
  };

  bool isVisible(Pane pane, double position) {
    if (pane == Pane.side && !hasSide) return false;
    final start = startOf(pane, position);
    return start < width && start + widthOf(pane) > 0;
  }

  /// How much of the chat's attention a sliding pane has taken, from 0 to 1.
  double coverAt(double position) => compact ? 0 : (position - 1).abs();

  EdgeInsets insetsFor(Pane pane, EdgeInsets window, TextDirection direction) {
    if (compact) return window;
    final sides = _directional(window, direction);
    return EdgeInsetsDirectional.fromSTEB(
      pane == Pane.list || pane == Pane.chat && !listDocked ? sides.start : 0,
      window.top,
      pane == Pane.side || pane == Pane.chat && !sideDocked ? sides.end : 0,
      window.bottom,
    ).resolve(direction);
  }

  static ({double start, double end}) _directional(
    EdgeInsets insets,
    TextDirection direction,
  ) => switch (direction) {
    TextDirection.ltr => (start: insets.left, end: insets.right),
    TextDirection.rtl => (start: insets.right, end: insets.left),
  };

  /// The fold that splits the window into a left and a right half.
  static ({double start, double end})? _hinge(
    MediaQueryData media,
    TextDirection direction,
  ) {
    final size = media.size;
    for (final bounds in DisplayFeatureSubScreen.avoidBounds(media)) {
      final splits = bounds.top <= 0 && bounds.bottom >= size.height;
      final leavesRoom =
          bounds.left >= _minHalfWidth &&
          size.width - bounds.right >= _minHalfWidth;
      if (!splits || !leavesRoom) continue;
      return switch (direction) {
        TextDirection.ltr => (start: bounds.left, end: bounds.right),
        TextDirection.rtl => (
          start: size.width - bounds.right,
          end: size.width - bounds.left,
        ),
      };
    }
    return null;
  }
}
