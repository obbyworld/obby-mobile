import 'dart:async';
import 'dart:math';
import 'dart:ui' show clampDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/drop_slot.dart';
import 'package:obby_mobile/ui/reorder/edge_scroll.dart';
import 'package:obby_mobile/ui/reorder/hold_to_lift_recognizer.dart';
import 'package:obby_mobile/ui/reorder/motion.dart';
import 'package:obby_mobile/ui/reorder/reorder_layout.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';
import 'package:obby_mobile/ui/reorder/reorder_session.dart';
import 'package:obby_mobile/ui/reorder/shifted_row.dart';

const hoverToOpen = Duration(milliseconds: 500);
const _settleDuration = Duration(milliseconds: 180);
const _undoDuration = Duration(seconds: 5);
const _scrollbarFade = Duration(milliseconds: 900);

/// How far a finger may slip off the side of the list and still drop.
const _sideReach = 48.0;

enum RowPhase {
  resting,

  /// A dragged row hovers this group and would drop into it.
  receiving,

  /// The row follows the finger above the list.
  lifted,
}

typedef ReorderRowBuilder = Widget Function(
  BuildContext context,
  String id,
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
    this.axis = Axis.vertical,
    this.padding = EdgeInsets.zero,
    this.groupIndent = 0,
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

  /// Called when a row dropped into a group that opened under it.
  final ValueChanged<String>? onGroupOpened;
  final Axis axis;
  final EdgeInsets padding;
  final double groupIndent;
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
  String? _hoverIntent;
  Timer? _scrollbarTimer;
  ScrollPosition? _watchedPosition;
  var _stoppedByThisTouch = false;
  Duration? _lastEdgeTick;
  Size? _screen;

  var _scrollCorrection = 0.0;
  ({String id, double start})? _keepInPlace;
  var _slidesNextBuild = false;
  VoidCallback? _closeUndoBar;

  ReorderLayout get _layout => _session?.layout ?? _restLayout;
  ReorderList get _shown => _lifted?.list ?? widget;
  bool get _isVertical => widget.axis == Axis.vertical;
  double get _leading => _isVertical
      ? widget.padding.top
      : _isReversed
      ? widget.padding.right
      : widget.padding.left;
  double get _trailing => widget.padding.along(widget.axis) - _leading;
  bool get _isReversed =>
      !_isVertical && Directionality.of(context) == TextDirection.rtl;
  AxisDirection get _axisDirection => _isVertical
      ? AxisDirection.down
      : _isReversed
      ? AxisDirection.left
      : AxisDirection.right;

  RenderBox get _viewport =>
      _viewportKey.currentContext!.findRenderObject()! as RenderBox;
  double get _viewportExtent => _along(_viewport.size.bottomRight(Offset.zero));

  double _along(Offset offset) => _isVertical ? offset.dy : offset.dx;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screen = MediaQuery.sizeOf(context);
    if (_screen != null && _screen != screen) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lifted != null) _cancel();
      });
    }
    _screen = screen;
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
    final move = _restLayout.step(id, forward: forward);
    if (move == null) return;
    _commit(move);
    _revealAfterBuild(id);
  }

  /// Moves a row to a place the reader picked from a list.
  void moveTo(String id, Placement place) {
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

  double _viewportPosition(Offset local) =>
      _isReversed ? _viewport.size.width - local.dx : _along(local);

  double _contentPosition(Offset local) =>
      _viewportPosition(local) + _scroll.position.pixels - _leading;

  /// The place on screen of a stretch of the list.
  Rect _globalRect(double start, double extent) {
    final size = _viewport.size;
    final padding = widget.padding;
    final position = start + _leading - _scroll.position.pixels;
    final local = _isVertical
        ? Rect.fromLTWH(
            padding.left,
            position,
            size.width - padding.horizontal,
            extent,
          )
        : Rect.fromLTWH(
            _isReversed ? size.width - position - extent : position,
            padding.top,
            extent,
            size.height - padding.vertical,
          );
    return _viewport.localToGlobal(local.topLeft) & local.size;
  }

  /// The place on screen of a visible row.
  Rect rectOf(String id) {
    final index = _layout.indexOf(id)!;
    return _globalRect(_layout.starts[index], _layout.visible[index].extent);
  }

  Drag? _lift(Offset finger) {
    final row = _lifted == null ? _rowAt(finger) : null;
    if (row?.scope == null) return null;
    _finishSettling();
    final rect = rectOf(row!.id);
    unawaited(HapticFeedback.mediumImpact());
    _finger.value = finger;
    _overlay.show();
    final lifted = _LiftedRow(
      id: row.id,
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
      if ((finger - lifted.liftedAt).distance <= dragSlop) return;
      setState(() => _session = ReorderSession(lifted.list.rows, lifted.id));
    }
    _track();
  }

  void _track({bool isScrolling = false}) {
    final session = _session!;
    final local = _viewport.globalToLocal(_finger.value);
    final size = _viewport.size;
    final across = _isVertical ? local.dx : local.dy;
    final breadth = _isVertical ? size.width : size.height;
    final position =
        clampDouble(_viewportPosition(local), 0, _viewportExtent - 0.5) +
        _scroll.position.pixels -
        _leading;
    final changed = session.track(
      position,
      isOutside: across < -_sideReach || across > breadth + _sideReach,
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

  void _updateHover() {
    final session = _session!;
    final target = session.target;
    final hovered = target.into;
    final opened = session.openedGroup;
    final intent = hovered != null && !session.layout.isOpen(hovered)
        ? 'open $hovered'
        : opened != null && hovered != opened && target.slot.group != opened
        ? 'close $opened'
        : null;
    if (intent == _hoverIntent) return;
    _hoverIntent = intent;
    _hoverTimer?.cancel();
    _hoverTimer = intent == null
        ? null
        : Timer(hoverToOpen, () => _changeOpenedGroup(session.target.into));
  }

  void _changeOpenedGroup(String? hovered) {
    final session = _session!;
    final gap = session.target.gap;
    final others = session.zones.others;
    final anchor =
        hovered ??
        (others.elementAtOrNull(gap) ?? others.elementAtOrNull(gap - 1))?.id;
    if (hovered != null) unawaited(HapticFeedback.lightImpact());
    setState(() {
      if (anchor != null) _keepRowInPlace(anchor);
      session.openGroup(hovered);
    });
    _hoverIntent = null;
    _hoverTimer = null;
    _applyKeepInPlace();
    _track();
  }

  double _edgeSpeed(double seconds) => edgeScrollSpeed(
    position: _viewportPosition(_viewport.globalToLocal(_finger.value)),
    extent: _viewportExtent,
    pickedUpAt: _viewportPosition(_viewport.globalToLocal(_lifted!.liftedAt)),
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
    final target = speed > 0
        ? min(
            position.pixels + step,
            max(
              position.pixels,
              min(
                end + _leading + room - _viewportExtent,
                position.maxScrollExtent,
              ),
            ),
          )
        : max(
            position.pixels + step,
            min(
              position.pixels,
              max(start + _leading - room, position.minScrollExtent),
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
    final lifted = _lifted!;
    final session = _session;
    if (session == null) {
      _endLift();
      if (_restLayout.find(lifted.id) != null) {
        widget.onActions?.call(lifted.id, _finger.value);
      }
      return;
    }
    final move = _stillPossible(session.move);
    if (move == null) {
      _cancel();
      return;
    }
    final into = session.target.into;
    _keepInPlace = into == null
        ? (id: lifted.id, start: session.zones.gapStart(session.target))
        : (
            id: into,
            start:
                _layout.starts[_layout.indexOf(into)!] +
                session.zones.shiftOf(into, session.target),
          );
    final keepsOpen = session.landsInOpenedGroup ? session.openedGroup : null;
    _endLift();
    if (keepsOpen != null) widget.onGroupOpened?.call(keepsOpen);
    _commit(move);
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

  void _cancel() {
    final session = _session;
    if (session?.openedGroup != null) {
      final others = session!.zones.others;
      final gap = session.target.gap;
      final near =
          others.elementAtOrNull(gap) ?? others.elementAtOrNull(gap - 1);
      if (near != null) _keepRowInPlace(near.id);
    }
    _endLift();
  }

  void _endLift() {
    final lifted = _lifted!;
    _hoverTimer?.cancel();
    _hoverTimer = null;
    _hoverIntent = null;
    _edgeTicker.stop();
    setState(() {
      _settling = _SettlingRow(lifted, from: _finger.value - lifted.grab);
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
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final l10n = L10n.of(context);
    messenger.clearSnackBars();
    final bar = messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.reorderMoved),
        duration: _undoDuration,
        persist: false,
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: l10n.reorderUndo,
          onPressed: () {
            if (!mounted) return;
            _slidesNextBuild = true;
            widget.onMove(move.reversed);
          },
        ),
      ),
    );
    void close() {
      if (messenger.mounted) bar.close();
    }

    _closeUndoBar = close;
    unawaited(
      bar.closed.then((_) {
        if (_closeUndoBar == close) _closeUndoBar = null;
      }),
    );
  }

  void _revealAfterBuild(String id) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final index = mounted ? _restLayout.indexOf(id) : null;
      if (index == null) return;
      final position = _scroll.position;
      final end = _restLayout.starts[index + 1] + _leading;
      final start = _restLayout.starts[index] + _leading;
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

  void _keepRowInPlace(String id) =>
      _keepInPlace = (id: id, start: _layout.starts[_layout.indexOf(id)!]);

  /// Scrolls by what the rows above a row grew or shrank, so it does not move.
  void _applyKeepInPlace() {
    final kept = _keepInPlace;
    _keepInPlace = null;
    final index = kept == null ? null : _layout.indexOf(kept.id);
    if (index == null) return;
    final position = _scroll.position;
    final longest = max<double>(
      0,
      _leading + _layout.extent + _trailing - _viewportExtent,
    );
    final target = clampDouble(
      position.pixels + _layout.starts[index] - kept!.start,
      0,
      max(longest, position.pixels),
    );
    _scrollCorrection += target - position.pixels;
    position.correctBy(target - position.pixels);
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
    if (_lifted == null) _applyKeepInPlace();
    final slides =
        !reducesMotion(context) &&
        (_session != null || _settling != null || _slidesNextBuild);
    _slidesNextBuild = false;
    final scrollView = CustomScrollView(
      key: _viewportKey,
      controller: _scroll,
      scrollDirection: widget.axis,
      slivers: [
        SliverPadding(
          padding: widget.padding,
          sliver: _rows(_layout, slides: slides),
        ),
      ],
    );
    final session = _session;
    final list = RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        HoldToLiftRecognizer:
            GestureRecognizerFactoryWithHandlers<HoldToLiftRecognizer>(
              () => HoldToLiftRecognizer(debugOwner: this),
              (recognizer) => recognizer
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
            foregroundPainter: session == null || session.target.into != null
                ? null
                : DropSlotPainter(
                    scroll: _scroll,
                    start: session.zones.gapStart(session.target) + _leading,
                    extent: session.zones.dragged.extent,
                    indent: session.target.slot.group == null
                        ? 0
                        : widget.groupIndent,
                    padding: widget.padding,
                    axisDirection: _axisDirection,
                    textDirection: Directionality.of(context),
                    color: Theme.of(context).colorScheme.primary,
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
    final isAway = row.id == _lifted?.id || row.id == _settling?.lifted.id;
    final phase = session?.target.into == row.id
        ? RowPhase.receiving
        : RowPhase.resting;
    return ShiftedRow(
      key: ValueKey(row.id),
      start: layout.starts[index],
      shift: session?.zones.shiftOf(row.id, session.target) ?? 0,
      scrollCorrection: _scrollCorrection,
      axisDirection: _axisDirection,
      slides: slides && !isAway,
      child: Visibility.maintain(
        visible: !isAway,
        child: Material(
          color: widget.background,
          child: _withActions(row, _shown.builder(context, row.id, phase)),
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
      animation: Listenable.merge([_finger, _settle]),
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
            child: lifted.list.builder(context, lifted.id, RowPhase.lifted),
          ),
        ),
      ),
    );
  }

  (Offset, double) _floatingOrigin() {
    final lifted = _lifted;
    if (lifted != null) return (_finger.value - lifted.grab, 1);
    final settling = _settling!;
    final id = settling.lifted.id;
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
    required this.id,
    required this.size,
    required this.grab,
    required this.liftedAt,
    required this.list,
  });

  final String id;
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
    if (_isCurrent) _list._cancel();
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
