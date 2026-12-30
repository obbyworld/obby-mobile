import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

enum ShortBoxSlot { child, more }

const _fade = 32.0;

/// Cuts [child] at [height] and shows [more] below it.
///
/// It knows whether that is needed within the same frame, so a list of these
/// never jumps. A child is not cut when it would save no space.
class ShortBox
    extends SlottedMultiChildRenderObjectWidget<ShortBoxSlot, RenderBox> {
  const new({
    required this.height,
    required this.more,
    required this.child,
    this.isAlwaysCut = false,
    super.key,
  });

  final double height;
  final Widget more;
  final Widget child;
  final bool isAlwaysCut;

  @override
  Iterable<ShortBoxSlot> get slots => ShortBoxSlot.values;

  @override
  Widget childForSlot(ShortBoxSlot slot) => switch (slot) {
    .child => child,
    .more => more,
  };

  @override
  RenderShortBox createRenderObject(BuildContext context) =>
      RenderShortBox(height: height, isAlwaysCut: isAlwaysCut);

  @override
  void updateRenderObject(BuildContext context, RenderShortBox renderObject) {
    renderObject
      ..height = height
      ..isAlwaysCut = isAlwaysCut;
  }
}

class RenderShortBox extends RenderBox
    with SlottedContainerRenderObjectMixin<ShortBoxSlot, RenderBox> {
  new({required this._height, required this._isAlwaysCut});

  double _height;
  double get height => _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  bool _isAlwaysCut;
  bool get isAlwaysCut => _isAlwaysCut;
  set isAlwaysCut(bool value) {
    if (value == _isAlwaysCut) return;
    _isAlwaysCut = value;
    markNeedsLayout();
  }

  bool _isCut = false;

  RenderBox get _child => childForSlot(.child)!;
  RenderBox get _more => childForSlot(.more)!;
  Iterable<RenderBox> get _shown => [_child, if (_isCut) _more];

  double get _cutAt => math.min(_height, _child.size.height);

  Offset _offsetOf(RenderBox child) =>
      child == _child ? Offset.zero : Offset(0, _cutAt);

  @override
  void performLayout() {
    final across = constraints.widthConstraints();
    _child.layout(across, parentUsesSize: true);
    _more.layout(across, parentUsesSize: true);
    final wasCut = _isCut;
    _isCut = _isAlwaysCut || _child.size.height > _height + _more.size.height;
    if (_isCut != wasCut) {
      markNeedsCompositingBitsUpdate();
      markNeedsSemanticsUpdate();
    }
    size = constraints.constrain(
      _isCut
          ? Size(_child.size.width, _cutAt + _more.size.height)
          : _child.size,
    );
  }

  @override
  bool get alwaysNeedsCompositing => _isCut;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_isCut) return context.paintChild(_child, offset);
    final area = offset & Size(size.width, _cutAt);
    context
      ..pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & area.size,
        (context, offset) => context.pushLayer(
          ShaderMaskLayer()
            ..maskRect = area
            ..blendMode = BlendMode.dstIn
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [1 - math.min(1, _fade / area.height), 1],
              colors: const [Color(0xff000000), Color(0x00000000)],
            ).createShader(Offset.zero & area.size),
          (context, offset) => context.paintChild(_child, offset),
          offset,
        ),
      )
      ..paintChild(_more, offset + _offsetOf(_more));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final offset = _offsetOf(child);
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = _isCut && position.dy >= _cutAt ? _more : _child;
    return result.addWithPaintOffset(
      offset: _offsetOf(child),
      position: position,
      hitTest: (result, position) => child.hitTest(result, position: position),
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _shown.forEach(visitor);
}
