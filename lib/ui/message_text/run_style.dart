import 'dart:ui';

import 'package:flutter/foundation.dart';

/// How the sender styled a stretch of text. The colours are the sender's own
/// and still have to be made readable.
@immutable
class RunStyle {
  const new({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.mono = false,
    this.reverse = false,
    this.ink,
    this.fill,
  });

  static const plain = RunStyle();

  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final bool mono;
  final bool reverse;
  final Color? ink;
  final Color? fill;

  RunStyle copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    bool? mono,
    bool? reverse,
  }) => RunStyle(
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    strike: strike ?? this.strike,
    mono: mono ?? this.mono,
    reverse: reverse ?? this.reverse,
    ink: ink,
    fill: fill,
  );

  RunStyle withColors(Color? ink, Color? fill) => RunStyle(
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
    mono: mono,
    reverse: reverse,
    ink: ink,
    fill: fill,
  );

  (bool, bool, bool, bool, bool, bool, Color?, Color?) get _fields =>
      (bold, italic, underline, strike, mono, reverse, ink, fill);

  @override
  bool operator ==(Object other) =>
      other is RunStyle && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() => [
    if (bold) 'bold',
    if (italic) 'italic',
    if (underline) 'underline',
    if (strike) 'strike',
    if (mono) 'mono',
    if (reverse) 'reverse',
    if (ink case final ink?) 'ink ${ink.toARGB32().toRadixString(16)}',
    if (fill case final fill?) 'fill ${fill.toARGB32().toRadixString(16)}',
  ].join(' ');
}
