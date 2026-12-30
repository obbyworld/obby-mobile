import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/ui/timeline/timeline_layout.dart';

class TimelineScrollController extends ScrollController {
  new(this.layout) : super(keepScrollOffset: false);

  final TimelineLayout layout;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => TimelineScrollPosition(
    layout: layout,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

/// Follows [TimelineLayout] for every offset that no gesture asked for.
class TimelineScrollPosition extends ScrollPositionWithSingleContext {
  new({
    required this.layout,
    required super.physics,
    required super.context,
    super.oldPosition,
  }) : super(initialPixels: layout.pixels, keepScrollOffset: false) {
    layout.moveScrollOffset = (pixels) => super.correctBy(pixels - this.pixels);
    layout.isResting = () =>
        layout.fingers == 0 &&
        (activity is IdleScrollActivity || pixels > layout.max);
  }

  final TimelineLayout layout;

  @override
  double get minScrollExtent => layout.min;

  @override
  double get maxScrollExtent => layout.max;

  @override
  void correctBy(double correction) {
    layout.correctedBy(correction);
    super.correctBy(correction);
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final misplacement = layout.misplacement(
      min: minScrollExtent,
      pixels: pixels,
      viewport: viewportDimension,
    );
    if (misplacement.abs() > TimelineLayout.negligible) {
      super.correctBy(misplacement);
      return false;
    }
    if (!super.applyContentDimensions(layout.min, layout.max)) return false;
    layout.commit();
    return true;
  }

  @override
  void didUpdateScrollPositionBy(double delta) {
    layout.moved(pixels);
    super.didUpdateScrollPositionBy(delta);
  }

  /// Goes to what arrived at the end while a finger was down. The drag ends
  /// later in the same event, so this waits until that is over.
  void catchUp() => scheduleMicrotask(() {
    if (activity != null && layout.hasEndToCatchUp) notifyListeners();
  });
}

/// The rows on one side of the split.
class TimelineRowSliver extends SliverMultiBoxAdaptorWidget {
  const new({
    required this.layout,
    required this.above,
    required super.delegate,
    super.key,
  });

  final TimelineLayout layout;
  final bool above;

  @override
  SliverMultiBoxAdaptorElement createElement() =>
      SliverMultiBoxAdaptorElement(this, replaceMovedChildren: true);

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderTimelineRows(
        childManager: context as SliverMultiBoxAdaptorElement,
        timeline: layout,
        above: above,
      );
}

class _RenderTimelineRows extends RenderSliverList {
  new({
    required super.childManager,
    required this.timeline,
    required this.above,
  });

  final TimelineLayout timeline;
  final bool above;

  @override
  void performLayout() {
    super.performLayout();
    final spans = <TimelineSpan>[];
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final index = indexOf(child);
      final offset = childScrollOffset(child);
      if (offset == null) continue;
      final extent = paintExtentOf(child);
      final row = above ? timeline.split - 1 - index : timeline.split + index;
      if (row == timeline.rows.length) break;
      spans.add(
        TimelineSpan(
          key: timeline.rows.keyAt(row),
          top: above ? -offset - extent : offset,
          extent: extent,
        ),
      );
    }
    timeline.reportRows(
      spans,
      above: above,
      extent: geometry!.scrollExtent,
      width: constraints.crossAxisExtent,
    );
  }
}
