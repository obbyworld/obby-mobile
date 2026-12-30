import 'dart:async';
import 'dart:math';
import 'dart:ui' show clampDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/drop_slot.dart';
import 'package:obby_mobile/ui/reorder/edge_scroll.dart';
import 'package:obby_mobile/ui/reorder/hold_to_lift_recognizer.dart';
import 'package:obby_mobile/ui/reorder/reorder_layout.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';
import 'package:obby_mobile/ui/reorder/reorder_session.dart';
import 'package:obby_mobile/ui/reorder/shifted_row.dart';
import 'package:obby_mobile/ui/reorder/undo_bar.dart';
import 'package:obby_mobile/ui/theme/motion.dart';

const hoverToOpen = Duration(milliseconds: 500);
const _settleDuration = Duration(milliseconds: 180);
const _scrollbarFade = Duration(milliseconds: 900);

/// How far a lifted row moves before letting go means a drop.
const _dragSlop = 8.0;

/// How far a finger may slip off the side of the list and still drop.
const _sideReach = 48.0;

enum RowPhase {
  resting,

  /// The dragged row would drop into this group.
  receiving,

  /// The row follows the finger above the list.
  lifted,
}

typedef ReorderRowBuilder = Widget Function(
  BuildContext context,
  ReorderRow row,
  RowPhase phase,
);

/// A scrolling list whose rows move by holding and dragging them.
///
/// Holding lifts a row. Letting go opens its actions, and moving drags it. The
/// list ignores new [rows] until the drop, then calls [onMove], which has to
/// update [rows] before it returns.
class ReorderList extends StatefulWidget {
  const new({
    required this.rows,
    required this.builder,
    required this.onMove,
    required this.background,
    this.onActions,
    this.moveToGroup,
    this.onGroupOpened,
    this.groupName,
    this.padding = EdgeInsets.zero,
    this.groupIndent = 0,
    this.undoInset = 0,
    this.showScrollbar = true,
    super.key,
  });

  final List<ReorderRow> rows;
  final ReorderRowBuilder builder;
  final ValueChanged<ReorderMove> onMove;

  /// Covers the rows that slide behind a row when a group opens or closes.
  final Color background;

  /// Called with the global position of the finger that opened the actions.
  final void Function(String id, Offset at)? onActions;

  /// What Move to folder does for a row, or null for a row that has no use for
  /// it.
  final VoidCallback? Function(String id)? moveToGroup;

  /// Called when a drag paused on a closed group and opened it.
  final ValueChanged<String>? onGroupOpened;

  /// The name of a group, to say where a row went.
  final String Function(String id)? groupName;
  final EdgeInsets padding;
  final double groupIndent;

  /// How far the undo bar stays above the end of the list.
  final double undoInset;
  final bool showScrollbar;

  @override
  State<ReorderList> createState() => ReorderListState();
}

class ReorderListState extends State<ReorderList>
    with TickerProviderStateMixin {
  final _scroll = ScrollController();
  final GlobalKey<State<StatefulWidget>> _viewportKey = GlobalKey();
  final _overlay = OverlayPortalController();
  final ValueNotifier<Offset> _finger = ValueNotifier(Offset.zero);
  late final _settle = AnimationController(
    vsync: this,
    duration: _settleDuration,
  )..addStatusListener(_onSettleStatus);
  late final Ticker _edgeTicker = createTicker(_onEdgeTick);

  late var _restLayout = ReorderLayout(widget.rows);
  _LiftedRow? _lifted;
  _SettlingRow? _settling;
  ReorderSession? _session;

  Timer? _hoverTimer;
  String? _hovered;
  Offset _pausedAt = Offset.zero;
  Timer? _scrollbarTimer;
  ScrollPosition? _watchedPosition;
  var _stoppedByThisTouch = false;
  Duration? _lastEdgeTick;
  Size? _screen;
  var _isHidden = false;

  var _slidesNextBuild = false;
  VoidCallback? _closeUndoBar;

  ReorderLayout get _layout => _session?.layout ?? _restLayout;
  ReorderList get _shown => _lifted?.list ?? widget;
  RenderBox get _viewport =>
      _viewportKey.currentContext!.findRenderObject()! as RenderBox;
  double get _viewportExtent => _viewport.size.height;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screen = MediaQuery.sizeOf(context);
    final turned = _screen != null && _screen != screen;
    _screen = screen;
    _isHidden = !TickerMode.valuesOf(context).enabled;
    if (!turned && !_isHidden) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_lifted != null) _endLift();
      if (_isHidden) _finishSettling();
    });
  }

  @override
  void didUpdateWidget(ReorderList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_lifted != null) return;
    final previous = _restLayout;
    _restLayout = ReorderLayout(widget.rows);
    _slidesNextBuild |= widget.rows.any(
      (row) =>
          row.isGroup &&
          previous.find(row.id) != null &&
          previous.isOpen(row.id) != row.open,
    );
  }

  @override
  void dispose() {
    _hoverTimer?.cancel();
    _scrollbarTimer?.cancel();
    _watchedPosition?.isScrollingNotifier.removeListener(_onScrollActivity);
    _edgeTicker.dispose();
    _settle.dispose();
    _finger.dispose();
    _scroll.dispose();
    if (_closeUndoBar case final close?) {
      SchedulerBinding.instance.addPostFrameCallback((_) => close());
    }
    super.dispose();
  }

  bool canStep(String id, {required bool forward}) =>
      _restLayout.step(id, forward: forward) != null;

  /// Moves a row by one place without dragging.
  void step(String id, {required bool forward}) {
    if (!mounted) return;
    final move = _restLayout.step(id, forward: forward);
    if (move == null) return;
    _commit(move);
    _revealAfterBuild(id);
  }

  /// Moves a row to a place the reader picked from a list.
  void moveTo(String id, Placement place) {
    if (!mounted) return;
    final row = _restLayout.find(id);
    if (row == null) return;
    final from = _restLayout.placementOf(row);
    if (from == place) return;
    _commit(ReorderMove(id, from: from, to: place));
    _revealAfterBuild(id);
  }

  bool _mayLift(PointerDownEvent event) =>
      _lifted == null &&
      !_stoppedByThisTouch &&
      !_isOnScrollbar(event) &&
      _rowAt(event.position)?.scope != null;

  bool _isOnScrollbar(PointerDownEvent event) {
    if (!widget.showScrollbar) return false;
    final isTouch = event.kind == PointerDeviceKind.touch;
    if (isTouch && _scrollbarTimer == null) return false;
    final x = _viewport.globalToLocal(event.position).dx;
    final fromEnd = Directionality.of(context) == TextDirection.ltr
        ? _viewport.size.width - x
        : x;
    return fromEnd < (isTouch ? kMinInteractiveDimension : 12);
  }

  ReorderRow? _rowAt(Offset global) {
    final position = _contentPosition(_viewport.globalToLocal(global));
    if (position < 0 || position >= _layout.extent) return null;
    return _layout.visible[_layout.starts.lastIndexWhere(
      (start) => start <= position,
    )];
  }

  double _contentPosition(Offset local) =>
      local.dy + _scroll.position.pixels - widget.padding.top;

  /// The place on screen of a visible row.
  Rect rectOf(String id) {
    final index = _layout.indexOf(id)!;
    final padding = widget.padding;
    final top = _layout.starts[index] + padding.top - _scroll.position.pixels;
    return _viewport.localToGlobal(Offset(padding.left, top)) &
        Size(
          _viewport.size.width - padding.horizontal,
          _layout.visible[index].extent,
        );
  }

  Drag? _lift(Offset finger) {
    final row = _lifted == null ? _rowAt(finger) : null;
    if (row?.scope == null || _isHidden) return null;
    _finishSettling();
    final rect = rectOf(row!.id);
    unawaited(HapticFeedback.mediumImpact());
    _finger.value = finger;
    _overlay.show();
    final lifted = _LiftedRow(
      row: row,
      size: rect.size,
      grab: finger - rect.topLeft,
      liftedAt: finger,
      list: widget,
    );
    setState(() => _lifted = lifted);
    return _RowDrag(this, lifted);
  }

  /// The recognizer reports the creep during the hold as its first update, so
  /// we take the grip from there.
  void _regrip(Offset creep) {
    final lifted = _lifted!;
    final finger = lifted.liftedAt + creep;
    lifted
      ..grab = lifted.grab + creep
      ..liftedAt = finger;
    _finger.value = finger;
  }

  void _follow(Offset finger) {
    _finger.value = finger;
    final lifted = _lifted!;
    if (_session == null) {
      if ((finger - lifted.liftedAt).distance <= _dragSlop) return;
      setState(
        () => _session = ReorderSession(lifted.list.rows, lifted.row.id),
      );
    }
    _track();
  }

  void _track({bool isScrolling = false}) {
    final session = _session!;
    final local = _viewport.globalToLocal(_finger.value);
    final size = _viewport.size;
    final changed = session.track(
      _contentPosition(
        Offset(0, clampDouble(local.dy, 0, _viewportExtent - 0.5)),
      ),
      isOutside: local.dx < -_sideReach || local.dx > size.width + _sideReach,
    );
    if (changed) {
      if (!isScrolling) unawaited(HapticFeedback.selectionClick());
      setState(() {});
    }
    _updateHover();
    if (_edgeSpeed(0) != 0 && !_edgeTicker.isActive) {
      _lastEdgeTick = null;
      _edgeTicker.start();
    }
  }

  /// Opens a closed group once the finger has rested on it for a while.
  void _updateHover() {
    final group = _session!.closedGroup;
    final hasPaused = (_finger.value - _pausedAt).distance <= _dragSlop;
    if (group == _hovered && hasPaused) return;
    _hovered = group;
    _pausedAt = _finger.value;
    _hoverTimer?.cancel();
    _hoverTimer = group == null
        ? null
        : Timer(hoverToOpen, () => _openGroup(group));
  }

  void _openGroup(String group) {
    unawaited(HapticFeedback.lightImpact());
    setState(() => _session!.openGroup(group));
    widget.onGroupOpened?.call(group);
    _track();
  }

  double _edgeSpeed(double seconds) => edgeScrollSpeed(
    position: _viewport.globalToLocal(_finger.value).dy,
    extent: _viewportExtent,
    pickedUpAt: _viewport.globalToLocal(_lifted!.liftedAt).dy,
    seconds: seconds,
  );

  void _onEdgeTick(Duration elapsed) {
    final last = _lastEdgeTick;
    _lastEdgeTick = elapsed;
    if (last == null) return;
    final speed = _edgeSpeed(elapsed.inMicroseconds / 1e6);
    if (speed == 0) {
      _edgeTicker.stop();
      return;
    }
    final position = _scroll.position;
    final (start, end) = _session!.zones.reach;
    final step = speed * (elapsed - last).inMicroseconds / 1e6;
    final room = _viewportExtent / 5;
    final top = widget.padding.top;
    final target = speed > 0
        ? min(
            position.pixels + step,
            max(
              position.pixels,
              min(end + top + room - _viewportExtent, position.maxScrollExtent),
            ),
          )
        : max(
            position.pixels + step,
            min(
              position.pixels,
              max(start + top - room, position.minScrollExtent),
            ),
          );
    if (target == position.pixels) {
      _edgeTicker.stop();
      return;
    }
    position.jumpTo(target);
    _track(isScrolling: true);
  }

  void _letGo() {
    final id = _lifted!.row.id;
    final session = _session;
    final move = _stillPossible(session?.move);
    _endLift();
    if (session == null && _restLayout.find(id) != null) {
      widget.onActions?.call(id, _finger.value);
    }
    if (move != null) _commit(move);
  }

  /// Rows can come and go during a drag, so we aim again with what is left.
  ReorderMove? _stillPossible(ReorderMove? move) {
    if (move == null) return null;
    final now = ReorderLayout(widget.rows);
    final group = move.to.group;
    if (now.find(move.id) == null) return null;
    if (group != null && now.find(group) == null) return null;
    var before = move.to.before;
    final frozen = _session!.layout;
    while (before != null && now.find(before)?.group != group) {
      before = frozen.after(frozen.find(before)!, without: move.id);
    }
    return ReorderMove(
      move.id,
      from: move.from,
      to: Placement(group: group, before: before),
    );
  }

  void _endLift() {
    _hoverTimer?.cancel();
    _hovered = null;
    _edgeTicker.stop();
    final from = _floatingOrigin().$1;
    setState(() {
      _settling = _SettlingRow(_lifted!, from: from);
      _lifted = null;
      _session = null;
      _restLayout = ReorderLayout(widget.rows);
    });
    _settle.duration = reducesMotion(context) ? Duration.zero : _settleDuration;
    _settle.forward(from: 0);
  }

  void _onSettleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finishSettling();
  }

  void _finishSettling() {
    if (_settling == null) return;
    _overlay.hide();
    setState(() => _settling = null);
  }

  void _commit(ReorderMove move) {
    _slidesNextBuild = true;
    widget.onMove(move);
    final l10n = L10n.of(context);
    final group = move.to.group;
    final list = _viewport.localToGlobal(Offset.zero) & _viewport.size;
    _closeUndoBar = showUndoBar(
      context,
      list: Rect.fromLTRB(
        list.left,
        list.top,
        list.right,
        list.bottom - widget.undoInset,
      ),
      message: group == null || group == move.from.group
          ? l10n.reorderMoved
          : l10n.reorderMovedTo(widget.groupName!(group)),
      onUndo: () {
        if (!mounted) return;
        _slidesNextBuild = true;
        widget.onMove(move.reversed);
      },
    );
  }

  void _revealAfterBuild(String id) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final index = mounted ? _restLayout.indexOf(id) : null;
      if (index == null) return;
      final position = _scroll.position;
      final end = _restLayout.starts[index + 1] + widget.padding.top;
      final start = _restLayout.starts[index] + widget.padding.top;
      final target = clampDouble(
        position.pixels,
        min(end - _viewportExtent, start),
        start,
      );
      if (target != position.pixels) {
        position.jumpTo(min(target, position.maxScrollExtent));
      }
    });
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    final position = _scroll.position;
    if (position == _watchedPosition) return false;
    _watchedPosition?.isScrollingNotifier.removeListener(_onScrollActivity);
    _watchedPosition = position;
    position.isScrollingNotifier.addListener(_onScrollActivity);
    return false;
  }

  void _onScrollActivity() {
    _scrollbarTimer?.cancel();
    _scrollbarTimer = Timer(_scrollbarFade, () => _scrollbarTimer = null);
    if (_watchedPosition!.isScrollingNotifier.value) return;
    _stoppedByThisTouch = true;
    scheduleMicrotask(() => _stoppedByThisTouch = false);
  }

  @override
  Widget build(BuildContext context) {
    final slides =
        !reducesMotion(context) &&
        (_session != null || _settling != null || _slidesNextBuild);
    _slidesNextBuild = false;
    final scrollView = CustomScrollView(
      key: _viewportKey,
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: widget.padding,
          sliver: _rows(_layout, slides: slides),
        ),
      ],
    );
    final session = _session;
    final theme = Theme.of(context);
    final list = RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        HoldToLiftRecognizer:
            GestureRecognizerFactoryWithHandlers<HoldToLiftRecognizer>(
              () => HoldToLiftRecognizer(debugOwner: this),
              (recognizer) => recognizer
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..mayLift = _mayLift
                ..onStart = _lift,
            ),
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(debugOwner: this),
              (recognizer) => recognizer.onSecondaryTapUp = _openActionsAt,
            ),
      },
      child: AbsorbPointer(
        absorbing: _lifted != null,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: _onMetrics,
          child: CustomPaint(
            foregroundPainter: session == null
                ? null
                : DropSlotPainter(
                    scroll: _scroll,
                    start:
                        session.zones.gapStart(session.target) +
                        widget.padding.top,
                    extent: session.zones.dragged.extent,
                    indent: session.group == null ? 0 : widget.groupIndent,
                    padding: widget.padding,
                    direction: Directionality.of(context),
                    color: theme.colorScheme.primary.withValues(alpha: 0.18),
                    guideColor: theme.dividerTheme.color!,
                  ),
            child: scrollView,
          ),
        ),
      ),
    );
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: _floatingRow,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: widget.showScrollbar
            ? Scrollbar(controller: _scroll, interactive: true, child: list)
            : list,
      ),
    );
  }

  Widget _rows(ReorderLayout layout, {required bool slides}) =>
      SliverVariedExtentList(
        itemExtentBuilder: (index, _) =>
            layout.visible.elementAtOrNull(index)?.extent,
        delegate: _KnownExtentDelegate(
          (context, index) => _row(context, layout, index, slides: slides),
          childCount: layout.visible.length,
          findChildIndexCallback: (key) =>
              layout.indexOf((key as ValueKey<String>).value),
          extent: layout.extent,
        ),
      );

  Widget _row(
    BuildContext context,
    ReorderLayout layout,
    int index, {
    required bool slides,
  }) {
    final row = layout.visible[index];
    final session = _session;
    final isAway = row.id == (_lifted ?? _settling?.lifted)?.row.id;
    final phase = session != null && session.group == row.id
        ? RowPhase.receiving
        : RowPhase.resting;
    return ShiftedRow(
      key: ValueKey(row.id),
      start: layout.starts[index],
      shift: session?.zones.shiftOf(row.id, session.target) ?? 0,
      slides: slides && !isAway,
      child: Visibility.maintain(
        visible: !isAway,
        child: Material(
          color: widget.background,
          child: _withActions(row, _shown.builder(context, row, phase)),
        ),
      ),
    );
  }

  Widget _withActions(ReorderRow row, Widget child) {
    if (row.scope == null) return child;
    final l10n = L10n.of(context);
    final onActions = widget.onActions;
    final moveToGroup = row.isGroup ? null : widget.moveToGroup?.call(row.id);
    return Semantics(
      container: true,
      customSemanticsActions: {
        if (_restLayout.step(row.id, forward: false) != null)
          CustomSemanticsAction(label: l10n.reorderMoveUp): () =>
              step(row.id, forward: false),
        if (_restLayout.step(row.id, forward: true) != null)
          CustomSemanticsAction(label: l10n.reorderMoveDown): () =>
              step(row.id, forward: true),
        CustomSemanticsAction(label: l10n.reorderMoveToFolder): ?moveToGroup,
        if (onActions != null)
          CustomSemanticsAction(label: l10n.reorderMoreActions): () =>
              onActions(row.id, rectOf(row.id).center),
      },
      child: child,
    );
  }

  void _openActionsAt(TapUpDetails details) {
    final row = _rowAt(details.globalPosition);
    if (row?.scope != null) {
      widget.onActions?.call(row!.id, details.globalPosition);
    }
  }

  Widget _floatingRow(BuildContext context) {
    final lifted = _lifted ?? _settling!.lifted;
    return AnimatedBuilder(
      animation: Listenable.merge([_finger, _settle, _scroll]),
      builder: (context, child) {
        final overlay =
            Overlay.of(this.context).context.findRenderObject()! as RenderBox;
        final (origin, opacity) = _floatingOrigin();
        final local = overlay.globalToLocal(origin);
        return Positioned(
          left: local.dx,
          top: local.dy,
          width: lifted.size.width,
          height: lifted.size.height,
          child: Opacity(opacity: opacity, child: child),
        );
      },
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: Material(
            type: MaterialType.transparency,
            child: lifted.list.builder(context, lifted.row, RowPhase.lifted),
          ),
        ),
      ),
    );
  }

  /// Where the lifted row is drawn, and how opaque. It never covers the name of
  /// the group that takes it.
  (Offset, double) _floatingOrigin() {
    if (_lifted case final lifted?) {
      final origin = _finger.value - lifted.grab;
      final session = _session;
      final group = session?.group;
      if (group == null) return (origin, 1);
      final free =
          rectOf(group).bottom + session!.zones.shiftOf(group, session.target);
      return (Offset(origin.dx, max(origin.dy, free)), 1);
    }
    final settling = _settling!;
    final id = settling.lifted.row.id;
    final progress = Curves.easeOutCubic.transform(_settle.value);
    final row = _restLayout.find(id);
    if (row == null) return (settling.from, 1 - progress);
    final isShown = _restLayout.indexOf(id) != null;
    final goal = rectOf(isShown ? id : row.group!);
    return (
      Offset.lerp(settling.from, goal.topLeft, progress)!,
      isShown ? 1 : 1 - progress,
    );
  }
}

class _LiftedRow {
  new({
    required this.row,
    required this.size,
    required this.grab,
    required this.liftedAt,
    required this.list,
  });

  final ReorderRow row;
  final Size size;

  /// The list as it was when the row left it.
  final ReorderList list;

  /// Where on the row the finger holds it.
  Offset grab;
  Offset liftedAt;
}

class _SettlingRow {
  const new(this.lifted, {required this.from});

  final _LiftedRow lifted;
  final Offset from;
}

/// Passes the pointer on until the list ends the lift by itself.
class _RowDrag extends Drag {
  new(this._list, this._lifted);

  final ReorderListState _list;
  final _LiftedRow _lifted;
  var _hasGrip = false;

  bool get _isCurrent => _list.mounted && _list._lifted == _lifted;

  @override
  void update(DragUpdateDetails details) {
    if (!_isCurrent) return;
    if (_hasGrip) {
      _list._follow(details.globalPosition);
    } else {
      _hasGrip = true;
      _list._regrip(details.delta);
    }
  }

  @override
  void end(DragEndDetails details) {
    if (_isCurrent) _list._letGo();
  }

  @override
  void cancel() {
    if (_isCurrent) _list._endLift();
  }
}

class _KnownExtentDelegate extends SliverChildBuilderDelegate {
  const new(
    super.builder, {
    required this.extent,
    super.childCount,
    super.findChildIndexCallback,
  });

  final double extent;

  @override
  double? estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) => extent;
}
