import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/slashes.dart';
import 'package:obby_mobile/ui/message_text/irc_palette.dart';
import 'package:obby_mobile/ui/message_text/piece_spans.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';
import 'package:obby_mobile/ui/message_text/run_style.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

enum TextFormat {
  bold('\x02'),
  italic('\x1d'),
  underline('\x1f'),
  strikethrough('\x1e'),
  monospace('\x11');

  new(this.code);

  final String code;

  bool isOn(RunStyle style) => switch (this) {
    bold => style.bold,
    italic => style.italic,
    underline => style.underline,
    strikethrough => style.strike,
    monospace => style.mono,
  };

  RunStyle turn(RunStyle style, {required bool isOn}) => switch (this) {
    bold => style.copyWith(bold: isOn),
    italic => style.copyWith(italic: isOn),
    underline => style.copyWith(underline: isOn),
    strikethrough => style.copyWith(strike: isOn),
    monospace => style.copyWith(mono: isOn),
  };
}

const _reset = '\x0f';
const _color = '\x03';
final _codes = RegExp(formatCode);

String withoutCodes(String raw) => raw.replaceAll(_codes, '');

/// The text of a field with a style for each character. [raw] has the styles as
/// the control codes of IRC.
class StyledText extends TextEditingController {
  /// Empty while all of the text is plain.
  List<RunStyle> _styles = const [];

  /// For what is typed next, after a change without a selection.
  RunStyle? _next;

  /// The first [plainUntil] characters get no codes, so a server can read them.
  String raw({int plainUntil = 0}) {
    if (_styles.isEmpty) return text;
    final raw = StringBuffer();
    var style = RunStyle.plain;
    for (var i = 0; i < text.length; i++) {
      // Each line can become a message of its own.
      final isPlain = i < plainUntil || text[i] == '\n';
      final next = isPlain ? RunStyle.plain : _styleAt(i);
      if (next != style) {
        if (style != RunStyle.plain) raw.write(_reset);
        raw.write(_codesOf(next));
        // A comma after the number of a colour starts a second one.
        if (next.ink != null && text[i] == ',') {
          raw.write(TextFormat.bold.code * 2);
        }
        style = next;
      }
      raw.writeCharCode(text.codeUnitAt(i));
    }
    if (style != RunStyle.plain) raw.write(_reset);
    return raw.toString();
  }

  void readRaw(String raw) {
    final read = raw.contains(_codes)
        ? RawText(raw, mostCharacters: raw.length, mostLines: raw.length)
        : null;
    final text = read?.text ?? raw;
    _next = null;
    _styles = [
      if (read != null)
        for (var i = 0; i < text.length; i++) read.styleAt(i),
    ];
    super.value = TextEditingValue(
      text: text,
      selection: .collapsed(offset: text.length),
    );
  }

  @override
  set value(TextEditingValue value) {
    if (value.text != text) {
      _styles = _stylesOf(value);
    } else if (value.selection != selection) {
      _next = null;
    }
    super.value = value;
  }

  bool isOn(TextFormat format) => _selected.every(format.isOn);

  void toggle(TextFormat format) {
    final isOn = this.isOn(format);
    _change((style) => format.turn(style, isOn: !isOn));
  }

  /// The colour of the whole selection, or null.
  Color? get ink {
    final inks = {for (final style in _selected) style.ink};
    return inks.length == 1 ? inks.single : null;
  }

  set ink(Color? ink) => _change((style) => style.withColors(ink, style.fill));

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) => _styles.isEmpty
      ? super.buildTextSpan(
          context: context,
          withComposing: withComposing,
          style: style,
        )
      : _spanOf(
          TextRange(start: 0, end: text.length),
          context,
          style ?? const TextStyle(),
          underlined: withComposing && value.isComposingRangeValid
              ? value.composing
              : TextRange.empty,
        );

  TextSpan selectedSpan(BuildContext context, TextStyle style) =>
      _spanOf(selection, context, style);

  TextSpan _spanOf(
    TextRange range,
    BuildContext context,
    TextStyle base, {
    TextRange underlined = TextRange.empty,
  }) {
    final colors = ObbyColors.of(context);
    RunStyle styleAt(int at) => at >= underlined.start && at < underlined.end
        ? _styleAt(at).copyWith(underline: true)
        : _styleAt(at);
    final spans = <TextSpan>[];
    for (var start = range.start, end = start; start < range.end; start = end) {
      final style = styleAt(start);
      while (end < range.end && styleAt(end) == style) {
        end++;
      }
      spans.add(
        TextSpan(
          text: text.substring(start, end),
          style: textStyleOf(style, base, colors, surface: colors.raised),
        ),
      );
    }
    return TextSpan(style: base, children: spans);
  }

  /// Both halves of a character have one style, because a span with half of one
  /// cannot be drawn.
  RunStyle _styleAt(int at) {
    if (_styles.isEmpty) return RunStyle.plain;
    final isSecondHalf = at > 0 && text.codeUnitAt(at) & 0xfc00 == 0xdc00;
    return _styles[isSecondHalf ? at - 1 : at];
  }

  /// Of the selection, or of what is typed next.
  List<RunStyle> get _selected => [
    if (selection.isCollapsed)
      _next ?? _styleOfInsertion(text, selection.end, '')
    else
      for (var i = selection.start; i < selection.end; i++) _styleAt(i),
  ];

  void _change(RunStyle Function(RunStyle style) change) {
    if (!selection.isValid) return;
    if (selection.isCollapsed) {
      _next = change(_selected.single);
    } else {
      final styles = [
        for (var i = 0; i < text.length; i++)
          if (i >= selection.start && i < selection.end)
            change(_styleAt(i))
          else
            _styleAt(i),
      ];
      _styles = _orNone(styles);
    }
    notifyListeners();
  }

  /// The keyboard of the system only tells us the whole new text, so we look
  /// for what is the same before and after the change.
  List<RunStyle> _stylesOf(TextEditingValue next) {
    if (_styles.isEmpty && (_next ?? RunStyle.plain) == RunStyle.plain) {
      return const [];
    }
    final shorter = min(text.length, next.text.length);
    final mostAfter = next.selection.isValid
        ? min(shorter, next.text.length - next.selection.end)
        : shorter;
    var after = 0;
    while (after < mostAfter &&
        text[text.length - 1 - after] ==
            next.text[next.text.length - 1 - after]) {
      after++;
    }
    var before = 0;
    while (before < shorter - after && text[before] == next.text[before]) {
      before++;
    }
    final removedUntil = text.length - after;
    final added = next.text.substring(before, next.text.length - after);
    final style =
        _next ??
        (before < removedUntil
            ? _styleAt(before)
            : _styleOfInsertion(text, before, added));
    return _orNone([
      for (var i = 0; i < before; i++) _styleAt(i),
      for (var i = 0; i < added.length; i++) style,
      for (var i = removedUntil; i < text.length; i++) _styleAt(i),
    ]);
  }

  /// What is typed gets the style around it. At the end of a style it goes on
  /// until the word ends.
  RunStyle _styleOfInsertion(String text, int at, String added) {
    if (at <= 0) return RunStyle.plain;
    final before = _styleAt(at - 1);
    if (at < text.length && _styleAt(at) == before) return before;
    final isSameWord =
        text[at - 1].trim().isNotEmpty &&
        (added.isEmpty || added[0].trim().isNotEmpty);
    return isSameWord ? before : RunStyle.plain;
  }

  static List<RunStyle> _orNone(List<RunStyle> styles) =>
      styles.every((style) => style == RunStyle.plain) ? const [] : styles;

  static String _codesOf(RunStyle style) {
    final color = style.ink == null
        ? -1
        : ircPalette.indexOf(style.ink!.toARGB32() & 0xffffff);
    return [
      if (color >= 0) '$_color${'$color'.padLeft(2, '0')}',
      for (final format in TextFormat.values)
        if (format.isOn(style)) format.code,
    ].join();
  }
}
