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
  }

  static const _snapToEndWithin = 30.0;
  static const _negligible = 0.001;

  final TimelineLayout layout;

  bool get _resting => activity is IdleScrollActivity;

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
      resting: _resting,
    );
    if (misplacement.abs() > _negligible) {
      super.correctBy(misplacement);
      return false;
    }
    if (!super.applyContentDimensions(layout.min, layout.max)) return false;
    layout.commit(resting: _resting);
    return true;
  }

  @override
  bool correctForNewDimensions(
    ScrollMetrics oldPosition,
    ScrollMetrics newPosition,
  ) => true;

  @override
  void didUpdateScrollPositionBy(double delta) {
    layout.moved(pixels);
    super.didUpdateScrollPositionBy(delta);
  }

  @override
  void goBallistic(double velocity) {
    if (!_settleAtEnd(velocity)) super.goBallistic(velocity);
  }

  /// A drag or fling that stops just above the end goes on to it, so the
  /// newest message is never left cut off.
  bool _settleAtEnd(double velocity) {
    if (_resting || !hasContentDimensions || !layout.canFollow) return false;
    final left = maxScrollExtent - pixels;
    if (left < 0.5 || left > _snapToEndWithin) return false;
    if (velocity.abs() > physics.toleranceFor(this).velocity) return false;
    beginActivity(
      BallisticScrollActivity(
        this,
        ScrollSpringSimulation(
          physics.spring,
          pixels,
          maxScrollExtent,
          velocity,
        ),
        context.vsync,
        shouldIgnorePointer,
      ),
    );
    return true;
  }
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

/// The space under the newest row.
class TimelineTrailingSliver extends SliverToBoxAdapter {
  const new({required this.layout, required super.child, super.key});

  final TimelineLayout layout;

  @override
  RenderSliverToBoxAdapter createRenderObject(BuildContext context) =>
      _RenderTimelineTrailing(layout);
}

class _RenderTimelineTrailing extends RenderSliverToBoxAdapter {
  new(this.timeline);

  final TimelineLayout timeline;

  @override
  void performLayout() {
    super.performLayout();
    timeline.reportTrailingExtent(geometry!.scrollExtent);
  }
}
