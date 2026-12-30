import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge_row.dart';
import 'package:obby_mobile/ui/timeline/timeline_labels.dart';
import 'package:obby_mobile/ui/timeline/timeline_layout.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';
import 'package:obby_mobile/ui/timeline/timeline_rows.dart';
import 'package:obby_mobile/ui/timeline/timeline_scroll.dart';
import 'package:obby_mobile/ui/timeline/timeline_scrubber.dart';
import 'package:obby_mobile/ui/timeline/timeline_skeleton.dart';

/// Finds the target and returns what puts it into the items, or null. The
/// timeline does not call that once the reader has moved on.
typedef TimelineTargetLoader = Future<VoidCallback?> Function(
  TimelineTarget target,
);

/// A list of items in time, in which nothing but a gesture moves the text.
class Timeline<T extends Object> extends StatefulWidget {
  new({
    required this.controller,
    required this.items,
    required this.idOf,
    required this.timeOf,
    required this.itemBuilder,
    this.loadOlder,
    this.loadNewer,
    this.loadAround,
    this.range,
    this.unreadId,
    this.start,
    this.jumpButtons,
  }) : super(key: ObjectKey(controller));

  /// Names the chat, so another controller starts a timeline of its own.
  final TimelineController controller;

  /// Oldest first, in a new list for each change.
  final List<T> items;

  /// Names an item for as long as it exists, whatever else about it changes.
  final Object Function(T item) idOf;
  final DateTime Function(T item) timeOf;

  /// Builds one row. It runs again only when the item is not equal to the one
  /// before, or when this function changes.
  final Widget Function(BuildContext context, T item) itemBuilder;

  /// Loads the page above the oldest item. Null when there is none.
  final TimelinePageLoader? loadOlder;

  /// Loads the page below the newest item. Null when that item is the present.
  final TimelinePageLoader? loadNewer;

  /// Finds what is not among the items. The host may replace all of them.
  final TimelineTargetLoader? loadAround;

  /// The known history, loaded or not. Without it there is no scrubber.
  final TimelineRange? range;

  /// The item under the line that marks what is new.
  final Object? unreadId;

  /// Shown above the oldest item once nothing older exists.
  final Widget? start;

  /// Shown in the corner while the newest item is out of reach.
  final Widget? jumpButtons;

  @override
  State<Timeline<T>> createState() => _TimelineState<T>();
}

/// A place the reader asked for. With `exact` it fails when the items around
/// the place are not there yet.
typedef _Place = bool Function({required bool exact});

class _TimelineState<T extends Object> extends State<Timeline<T>>
    with SingleTickerProviderStateMixin {
  static const _loadWithin = 800.0;
  static const _chromeStays = Duration(milliseconds: 1200);
  static const _fingerRests = Duration(milliseconds: 150);

  final _layout = TimelineLayout();
  late final _scroll = TimelineScrollController(_layout);
  TimelineScrollPosition get _position =>
      _scroll.position as TimelineScrollPosition;

  late final _older = TimelineEdge(older: true, onChange: _edgeChanged);
  late final _newer = TimelineEdge(older: false, onChange: _edgeChanged);

  TimelineRows _rows = TimelineRows.empty;
  ({List<T> items, bool namesFirstDay})? _rowsFrom;

  late final _chrome = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 100),
    reverseDuration: const Duration(milliseconds: 300),
  );
  Timer? _chromeTimer;

  final _days = ValueNotifier<List<TimelineDay>>(const []);
  final _scrubbed = ValueNotifier<double?>(null);
  Timer? _restTimer;
  VoidCallback? _searchScrubbed;
  bool _touchesThumb = false;

  /// From the first touch of the thumb until it fades.
  bool _isScrubbing = false;

  ValueGetter<bool>? _awaited;
  bool _covered = false;
  bool _frameIsWatched = false;

  @override
  void initState() {
    super.initState();
    _layout
      ..addListener(_watchFrame)
      ..onGesture = _forgetAwaited;
    _chrome.addStatusListener((status) {
      if (status.isDismissed) setState(() => _isScrubbing = false);
    });
    final start = widget.controller.position;
    widget.controller.attach(_layout, _goTo);
    _updateRows();
    if (!_layout.goTo(start)) {
      _covered = widget.loadAround != null;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_restore(start));
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.accessibleNavigationOf(context)) _chrome.value = 1;
  }

  @override
  void didUpdateWidget(Timeline<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateRows();
    if (_awaited?.call() ?? false) _forgetAwaited();
  }

  @override
  void dispose() {
    widget.controller.detach(_layout);
    _chromeTimer?.cancel();
    _restTimer?.cancel();
    _chrome.dispose();
    _scroll.dispose();
    _days.dispose();
    _scrubbed.dispose();
    _layout.dispose();
    super.dispose();
  }

  // Rows and pages

  void _updateRows() {
    final items = widget.items;
    final from = (items: items, namesFirstDay: widget.loadOlder == null);
    if (from != _rowsFrom) {
      _rowsFrom = from;
      _rows = TimelineRows.of(
        items.length,
        idOf: (item) => widget.idOf(items[item]),
        timeOf: (item) => widget.timeOf(items[item]),
        nameFirstDay: from.namesFirstDay,
      );
    }
    _older.update(widget.loadOlder, _rows);
    _newer.update(widget.loadNewer, _rows);
    _layout
      ..canFollow = widget.loadNewer == null
      ..holdsStart = widget.loadOlder == null
      ..replaceRows(_rows);
  }

  void _edgeChanged() {
    if (!mounted) return;
    setState(() {});
    _watchFrame();
  }

  void _watchFrame() {
    if (_frameIsWatched) return;
    _frameIsWatched = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _frameIsWatched = false;
      if (mounted) _frameDone();
    });
  }

  void _frameDone() {
    widget.controller.sync();
    final days = TimelineLabels.daysNearby(_layout);
    if (!listEquals(days, _days.value)) _days.value = days;
    if (_covered || _scrubbed.value != null) return;
    if (_layout.pixels - _layout.min < _loadWithin) {
      unawaited(_older.loadIfIdle());
    }
    if (_layout.max - _layout.pixels < _loadWithin) {
      unawaited(_newer.loadIfIdle());
    }
  }

  // Going to a place

  Future<bool> _goTo(TimelineTarget target, double alignment) => _reach(
    target,
    ({required exact}) => switch (target) {
      TimelineItemTarget(:final id) => _layout.goTo(
        TimelinePosition(id, alignment),
      ),
      TimelineTimeTarget(:final time) => _layout.goToTime(
        time,
        alignment,
        exact: exact,
      ),
      TimelineLatestTarget() => _layout.followLatest(),
    },
  );

  Future<void> _restore(TimelinePosition start) async {
    final target = start.isLatest
        ? const TimelineLatestTarget()
        : TimelineItemTarget(start.id!);
    try {
      await _goTo(target, start.alignment);
    } finally {
      if (mounted) _uncover();
    }
  }

  void _uncover() {
    setState(() => _covered = false);
    _watchFrame();
  }

  Future<bool> _reach(TimelineTarget target, _Place place) async {
    if (_scroll.hasClients) {
      _position.goIdle();
    }
    _awaited = null;
    if (place(exact: true)) {
      _uncover();
      return true;
    }
    final load = widget.loadAround;
    if (load == null) return false;
    var isShown = false;
    var arrived = false;
    bool take() => arrived = place(exact: !isShown);
    _awaited = take;
    VoidCallback? show;
    try {
      show = await load(target);
    } finally {
      if (show == null && identical(_awaited, take)) _awaited = null;
    }
    if (!mounted || !identical(_awaited, take)) return arrived;
    isShown = true;
    show!();
    await SchedulerBinding.instance.endOfFrame;
    if (identical(_awaited, take)) _awaited = null;
    return arrived;
  }

  void _forgetAwaited() => _awaited = null;

  // The scrubber

  void _touchThumb() {
    _position.goIdle();
    _touchesThumb = true;
    setState(() => _isScrubbing = true);
    _showChrome();
  }

  void _scrub(TimelineRange range, double fraction) {
    _scrubbed.value = fraction;
    _restTimer?.cancel();
    if (_layout.scrubTo(range, fraction)) {
      _forgetAwaited();
      _searchScrubbed = null;
      setState(() => _covered = false);
      return;
    }
    if (widget.loadAround == null) {
      _layout.goToTime(range.timeAt(fraction), fraction, exact: false);
      setState(() {});
      return;
    }
    void search() => unawaited(_findScrubbed(range, fraction));
    _searchScrubbed = search;
    _restTimer = Timer(_fingerRests, search);
    setState(() => _covered = true);
  }

  Future<void> _findScrubbed(TimelineRange range, double fraction) async {
    _searchScrubbed = null;
    final time = range.timeAt(fraction);
    try {
      await _reach(
        TimelineTimeTarget(time),
        ({required exact}) =>
            _layout.scrubTo(range, fraction) ||
            !exact && _layout.goToTime(time, fraction, exact: false),
      );
    } finally {
      final isLatest = _scrubbed.value == fraction && _searchScrubbed == null;
      if (mounted && isLatest) {
        _uncover();
        if (!_touchesThumb) _releaseScrubber();
      }
    }
  }

  void _letGoOfThumb() {
    _touchesThumb = false;
    _restTimer?.cancel();
    if (!_covered) return _releaseScrubber();
    _searchScrubbed?.call();
  }

  void _releaseScrubber() {
    _scrubbed.value = null;
    _hideChromeSoon();
    _watchFrame();
  }

  void _showChrome() {
    _chromeTimer?.cancel();
    _chrome.forward();
  }

  void _hideChromeSoon() {
    _chromeTimer?.cancel();
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _chromeTimer = Timer(_chromeStays, () => _chrome.reverse());
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || _scrubbed.value != null) return false;
    if (notification is ScrollStartNotification) _showChrome();
    if (notification is ScrollEndNotification) _hideChromeSoon();
    return false;
  }

  /// The timeline can be gone before the finger that was on it lifts.
  void _liftFinger(PointerEvent _) {
    if (!mounted) return;
    _layout.fingers--;
    _position.catchUp();
  }

  // The tree

  @override
  Widget build(BuildContext context) {
    final staysUp = MediaQuery.accessibleNavigationOf(context);
    final showsDate = widget.range != null && (staysUp || _isScrubbing);
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: _covered,
          child: ExcludeSemantics(
            excluding: _covered,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: Listener(
                onPointerDown: (_) => _layout.fingers++,
                onPointerUp: _liftFinger,
                onPointerCancel: _liftFinger,
                child: _buildRows(context),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _days,
          builder: (context, _, _) => TimelineLabels(
            layout: _layout,
            stuckOpacity: showsDate ? kAlwaysDismissedAnimation : _chrome,
            unreadId: widget.unreadId,
          ),
        ),
        if (_covered) const TimelineSkeleton(),
        if (widget.jumpButtons case final buttons? when staysUp || !showsDate)
          _buildJumpButtons(buttons, besideDate: showsDate),
        if (widget.range case final range?)
          TimelineScrubber(
            layout: _layout,
            range: range,
            opacity: _chrome,
            pending: _scrubbed,
            showsDate: showsDate,
            onTouch: _touchThumb,
            onScrub: _scrub,
            onRelease: _letGoOfThumb,
            onPickDay: (day) => unawaited(widget.controller.jumpToTime(day)),
          ),
      ],
    );
  }

  /// The date takes the end of the screen, so the buttons beside it go to the
  /// start.
  Widget _buildJumpButtons(Widget buttons, {required bool besideDate}) =>
      ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) =>
            widget.controller.intent == TimelineIntent.following
            ? const SizedBox.shrink()
            : Align(
                alignment: besideDate
                    ? AlignmentDirectional.bottomStart
                    : AlignmentDirectional.bottomEnd,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: 16,
                    end: besideDate ? 0 : kMinInteractiveDimension + 8,
                    bottom: 16,
                  ),
                  child: buttons,
                ),
              ),
      );

  Widget _buildRows(BuildContext context) {
    final TimelineLayout(:rows, :split, :generation) = _layout;
    final below = ValueKey(('below', generation));
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: CustomScrollView(
        controller: _scroll,
        center: below,
        scrollCacheExtent: const ScrollCacheExtent.viewport(0.5),
        semanticChildCount: rows.length,
        slivers: [
          SliverToBoxAdapter(
            child: widget.loadOlder == null
                ? ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: TimelineEdgeRow.height,
                    ),
                    child: Center(child: widget.start),
                  )
                : TimelineEdgeRow(_older),
          ),
          TimelineRowSliver(
            key: ValueKey(('above', generation)),
            layout: _layout,
            above: true,
            delegate: _delegate(split, (index) => split - 1 - index),
          ),
          TimelineRowSliver(
            key: below,
            layout: _layout,
            above: false,
            delegate: _delegate(
              rows.length - split + 1,
              (index) => split + index,
            ),
          ),
        ],
      ),
    );
  }

  /// [flip] turns the index in a sliver into a row and back.
  SliverChildDelegate _delegate(int count, int Function(int) flip) =>
      SliverChildBuilderDelegate(
        (context, index) => _buildRow(flip(index)),
        childCount: count,
        semanticIndexCallback: (_, index) => flip(index),
      );

  Widget _buildRow(int row) {
    final rows = _layout.rows;
    if (row == rows.length) {
      return widget.loadNewer == null
          ? const SizedBox(height: 8)
          : TimelineEdgeRow(_newer);
    }
    final key = rows.keyAt(row);
    return KeyedSubtree(
      key: _RowKey(this, key),
      child: key is TimelineDay
          ? TimelineDayRow(key)
          : Semantics(
              label: key == widget.unreadId
                  ? L10n.of(context).timelineNew
                  : null,
              child: _ItemRow(
                item: widget.items[rows.itemAt(row)],
                builder: widget.itemBuilder,
              ),
            ),
    );
  }
}

/// Lets a row keep its state when it crosses to the other sliver.
@immutable
class _RowKey extends GlobalKey {
  const new(this.timeline, this.row) : super.constructor();

  final Object timeline;
  final Object row;

  @override
  bool operator ==(Object other) =>
      other is _RowKey &&
      identical(other.timeline, timeline) &&
      other.row == row;

  @override
  int get hashCode => Object.hash(identityHashCode(timeline), row);
}

class _ItemRow<T extends Object> extends StatefulWidget {
  const new({required this.item, required this.builder});

  final T item;
  final Widget Function(BuildContext context, T item) builder;

  @override
  State<_ItemRow<T>> createState() => _ItemRowState<T>();
}

class _ItemRowState<T extends Object> extends State<_ItemRow<T>> {
  Widget? _built;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _built = null;
  }

  @override
  void didUpdateWidget(_ItemRow<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.item != oldWidget.item || widget.builder != oldWidget.builder) {
      _built = null;
    }
  }

  @override
  Widget build(BuildContext context) =>
      _built ??= widget.builder(context, widget.item);
}
