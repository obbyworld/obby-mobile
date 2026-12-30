import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Opens [child] in a sheet as tall as its content, up to the whole window.
///
/// Like [showObbyListSheet] it is a route that closes with a drag, a tap
/// outside or system back, stays above the keyboard, and is a centred dialog on
/// a wide window.
Future<T?> showObbySheet<T>(
  BuildContext context, {
  required Widget child,
  String? title,
}) => _open(
  context,
  title: title,
  fitsContent: true,
  builder: (context, scroll) => child,
);

/// Opens a list that starts at half the window and grows to all of it. Give the
/// scroll controller to the list, so a drag on it moves the sheet at its top.
Future<T?> showObbyListSheet<T>(
  BuildContext context, {
  required ScrollableWidgetBuilder builder,
  String? title,
}) => _open(context, title: title, fitsContent: false, builder: builder);

Future<T?> _open<T>(
  BuildContext context, {
  required String? title,
  required bool fitsContent,
  required ScrollableWidgetBuilder builder,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _SheetRoute<T>(
      title: title,
      fitsContent: fitsContent,
      builder: builder,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

const _settle = Duration(milliseconds: 200);
const _flingSpeed = 700.0;
const _sheetWidth = 640.0;
const _dialogWidth = 480.0;
const _dialogListHeight = 560.0;
const _dialogMargin = 24.0;
const _leastContent = 48.0;
const _half = 0.5;

class _SheetRoute<T> extends PopupRoute<T> {
  new({
    required this.title,
    required this.fitsContent,
    required this.builder,
    required this.themes,
    required this.barrierLabel,
  });

  final String? title;
  final bool fitsContent;
  final ScrollableWidgetBuilder builder;
  final CapturedThemes themes;

  /// How much of the resting sheet is left on screen while it is dragged away.
  final _shown = ValueNotifier<double>(1);

  @override
  final String barrierLabel;

  @override
  Color get barrierColor => Colors.black54;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration => _settle;

  @override
  Widget buildModalBarrier() => AnimatedBuilder(
    animation: Listenable.merge([animation, _shown]),
    builder: (context, _) => ModalBarrier(
      color: barrierColor.withValues(
        alpha: barrierColor.a * animation!.value * _shown.value,
      ),
      semanticsLabel: barrierLabel,
    ),
  );

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: DisplayFeatureSubScreen(
        child: _Sheet(
          title: title,
          fitsContent: fitsContent,
          builder: builder,
          shown: _shown,
          entrance: animation,
        ),
      ),
    ),
  );

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }
}

class _Sheet extends StatefulWidget {
  const new({
    required this.title,
    required this.fitsContent,
    required this.builder,
    required this.shown,
    required this.entrance,
  });

  final String? title;
  final bool fitsContent;
  final ScrollableWidgetBuilder builder;
  final ValueNotifier<double> shown;
  final Animation<double> entrance;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  final _extent = DraggableScrollableController();
  late final _entrance = CurvedAnimation(
    parent: widget.entrance,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  double? _headerHeight;
  double? _contentHeight;

  /// The largest and the resting size, as a share of [_room].
  double _max = 1;
  double _rest = _half;
  double _room = 1;
  bool _isDialog = false;

  @override
  void dispose() {
    _entrance.dispose();
    _extent.dispose();
    super.dispose();
  }

  bool _onExtent(DraggableScrollableNotification notification) {
    widget.shown.value = (notification.extent / _rest).clamp(0, 1);
    if (notification.extent == 0) unawaited(_close());
    return true;
  }

  Future<void> _close() async {
    await Navigator.maybePop(context);
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) _goTo(_rest);
  }

  void _goTo(double size) {
    if (_reducesMotion(context)) {
      _extent.jumpTo(size);
    } else {
      _extent.animateTo(size, duration: _settle, curve: Curves.easeOutCubic);
    }
  }

  void _dragHandle(DragUpdateDetails details) =>
      _extent.jumpTo((_extent.size - details.delta.dy / _room).clamp(0, _max));

  void _releaseHandle(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final size = _extent.size;
    final stops = {0.0, _rest, _max};
    final wanted = switch (velocity) {
      > _flingSpeed => stops.where((stop) => stop < size),
      < -_flingSpeed => stops.where((stop) => stop > size),
      _ => stops,
    };
    _goTo(
      wanted.fold(
        velocity > _flingSpeed ? 0 : _max,
        (best, stop) => (stop - size).abs() < (best - size).abs() ? stop : best,
      ),
    );
  }

  void _tapHandle() {
    if (_rest == _max) {
      unawaited(_close());
    } else {
      _goTo(_extent.size < _max ? _max : _rest);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final window = constraints.biggest;
        _isDialog = !isCompact(media.copyWith(size: window));
        return _isDialog
            ? _buildDialog(media, window)
            : _buildBottomSheet(media, window);
      },
    );
  }

  double? _naturalHeight(double bottomInset) =>
      switch ((_headerHeight, _contentHeight)) {
        (final header?, final content?) when widget.fitsContent =>
          header + content + bottomInset,
        _ => null,
      };

  Widget _buildBottomSheet(MediaQueryData media, Size window) {
    _room = window.height - media.viewPadding.top - 8;
    final natural = _naturalHeight(media.viewPadding.bottom);
    _max = natural == null ? 1 : math.min(1, natural / _room);
    _rest = widget.fitsContent ? _max : _half;
    return _place(
      alignment: Alignment.bottomCenter,
      size: Size(math.min(_sheetWidth, window.width), _room),
      min: 0,
      snaps: !widget.fitsContent,
      keyboard: media.viewInsets.bottom,
      bottomInset: media.viewPadding.bottom,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ObbyRadius.panel),
        ),
      ),
      header: _HandleHeader(
        title: widget.fitsContent ? null : widget.title,
        expands: _rest < _max,
        onTap: _tapHandle,
        onDragUpdate: _dragHandle,
        onDragEnd: _releaseHandle,
      ),
    );
  }

  Widget _buildDialog(MediaQueryData media, Size window) {
    final available =
        window.height -
        math.max(media.viewPadding.vertical, media.viewInsets.bottom) -
        2 * _dialogMargin;
    final wanted = widget.fitsContent
        ? _naturalHeight(0) ?? available
        : _dialogListHeight;
    _room = math.min(wanted, available);
    _max = 1;
    _rest = 1;
    return _place(
      alignment: Alignment.center,
      size: Size(
        math.min(
          _dialogWidth * textScaleOf(media),
          window.width - 2 * _dialogMargin,
        ),
        _room,
      ),
      min: 1,
      snaps: false,
      margin: media.viewInsets.bottom,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ObbyRadius.panel),
      ),
      header: _DialogHeader(title: widget.title),
    );
  }

  /// Both forms share this tree, so turning or unfolding the device keeps what
  /// was typed and scrolled.
  Widget _place({
    required Alignment alignment,
    required Size size,
    required double min,
    required bool snaps,
    required ShapeBorder shape,
    required Widget header,
    double margin = 0,
    double keyboard = 0,
    double bottomInset = 0,
  }) {
    final fades = min == 1 || _reducesMotion(context);
    double liftAt(double height) => math.min(keyboard, size.height - height);
    return Padding(
      padding: EdgeInsets.only(bottom: margin),
      child: Align(
        alignment: alignment,
        child: SizedBox.fromSize(
          size: size,
          child: Flow(
            clipBehavior: Clip.none,
            delegate: _Raised(
              entrance: _entrance,
              extent: _extent,
              fades: fades,
              liftAt: liftAt,
            ),
            children: [
              NotificationListener<DraggableScrollableNotification>(
                onNotification: _onExtent,
                child: DraggableScrollableSheet(
                  controller: _extent,
                  minChildSize: min,
                  initialChildSize: _rest,
                  maxChildSize: _max,
                  snap: true,
                  snapSizes: snaps ? const [_half] : null,
                  builder: (context, scroll) => _Surface(
                    shape: shape,
                    heightFor: (height) => math.max(
                      (_headerHeight ?? 0) + _leastContent,
                      math.max(height, _rest * size.height) -
                          (keyboard - liftAt(height)),
                    ),
                    child: Column(
                      children: [
                        _Measured(
                          onHeight: (height) =>
                              setState(() => _headerHeight = height),
                          child: header,
                        ),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: math.max(0, bottomInset - keyboard),
                            ),
                            child: _buildContent(scroll),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(ScrollController scroll) {
    final media = MediaQuery.of(context);
    final content = Builder(
      builder: (context) => widget.builder(context, scroll),
    );
    return MediaQuery(
      data: media.copyWith(
        padding: EdgeInsets.zero,
        viewPadding: EdgeInsets.zero,
        viewInsets: EdgeInsets.zero,
      ),
      child: widget.fitsContent
          ? SingleChildScrollView(
              controller: scroll,
              child: _Measured(
                onHeight: (height) => setState(() => _contentHeight = height),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SheetTitle(_isDialog ? null : widget.title),
                    content,
                  ],
                ),
              ),
            )
          : content,
    );
  }
}

bool _reducesMotion(BuildContext context) {
  final media = MediaQuery.of(context);
  return media.disableAnimations || media.reduceMotion;
}

/// Slides the sheet in, and lifts it by the height of the keyboard.
class _Raised extends FlowDelegate {
  new({
    required this.entrance,
    required this.extent,
    required this.fades,
    required this.liftAt,
  }) : super(repaint: Listenable.merge([entrance, extent]));

  final Animation<double> entrance;
  final DraggableScrollableController extent;
  final bool fades;

  /// How far a sheet of a given height rises.
  final double Function(double height) liftAt;

  @override
  void paintChildren(FlowPaintingContext context) {
    final height = extent.size * context.size.height;
    final lift = liftAt(height);
    final hidden = fades ? 0.0 : (1 - entrance.value) * (height + lift);
    context.paintChild(
      0,
      transform: Matrix4.translationValues(0, hidden - lift, 0),
      opacity: fades ? entrance.value : 1,
    );
  }

  @override
  bool shouldRepaint(_Raised old) => true;
}

class _Surface extends StatelessWidget {
  const new({
    required this.shape,
    required this.heightFor,
    required this.child,
  });

  final ShapeBorder shape;

  /// How tall the content is laid out for a surface of a given height. Below
  /// its resting height the content keeps its layout and slides off the screen.
  final double Function(double height) heightFor;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = heightFor(constraints.maxHeight);
      return Material(
        color: ObbyColors.of(context).pane,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: height,
          maxHeight: height,
          child: child,
        ),
      );
    },
  );
}

class _HandleHeader extends StatelessWidget {
  const new({
    required this.title,
    required this.expands,
    required this.onTap,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final String? title;
  final bool expands;
  final VoidCallback onTap;
  final GestureDragUpdateCallback onDragUpdate;
  final GestureDragEndCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: onDragUpdate,
      onVerticalDragEnd: onDragEnd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Semantics(
              button: true,
              label: expands
                  ? words.collapsedIconTapHint
                  : words.modalBarrierDismissLabel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: SizedBox.square(
                  dimension: kMinInteractiveDimension,
                  child: Center(
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: ObbyColors.of(context).muted,
                      ),
                      child: const SizedBox(width: 32, height: 4),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _SheetTitle(title),
        ],
      ),
    );
  }
}

class _DialogHeader extends StatelessWidget {
  const new({required this.title});

  final String? title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 8, 8),
    child: Row(
      children: [
        Expanded(child: title == null ? const SizedBox() : _Title(title!)),
        IconButton(
          tooltip: L10n.of(context).close,
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const new(this.text);

  final String? text;

  @override
  Widget build(BuildContext context) => switch (text) {
    final text? => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: _Title(text),
    ),
    null => const SizedBox.shrink(),
  };
}

class _Title extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    namesRoute: true,
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

/// Reports the height its child wants, after the frame that laid it out.
class _Measured extends SingleChildRenderObjectWidget {
  const new({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  new(this.onHeight);

  ValueChanged<double> onHeight;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _reported) return;
    _reported = height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) onHeight(height);
    });
  }
}
