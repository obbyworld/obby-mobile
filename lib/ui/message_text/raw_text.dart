import 'dart:typed_data';
import 'dart:ui';

import 'package:obby_mobile/ui/message_text/irc_palette.dart';
import 'package:obby_mobile/ui/message_text/run_style.dart';

const _mostMarks = 4;
const _mostStyles = 0xffff;

final _colorNumbers = RegExp(r'(\d{1,2})(?:,(\d{1,2}))?');
final _hexColors = RegExp('([0-9a-fA-F]{6})(?:,([0-9a-fA-F]{6}))?');
final _mark = RegExp(r'\p{M}', unicode: true);

/// A message without its control codes, and the style of each character.
class RawText {
  /// Reads at most [mostCharacters] visible characters on [mostLines] lines.
  factory(String raw, {required int mostCharacters, required int mostLines}) =>
      _Reader(raw, mostCharacters, mostLines).read();
  new _(this.text, this._styleOf, this._styles, {required this.isCut});

  final String text;
  final Uint16List _styleOf;
  final List<RunStyle> _styles;

  /// Whether there is more of the message than this.
  final bool isCut;

  RunStyle styleAt(int index) => _styles[_styleOf[index]];

  bool hasSameStyle(int a, int b) => _styleOf[a] == _styleOf[b];
}

class _Reader {
  new(this.raw, this.mostCharacters, this.mostLines);

  final String raw;
  final int mostCharacters;
  final int mostLines;

  final _text = StringBuffer();
  late final _styleOf = Uint16List(mostCharacters + 1);
  final List<RunStyle> _styles = [RunStyle.plain];
  final Map<RunStyle, int> _numbers = {RunStyle.plain: 0};
  RunStyle _style = RunStyle.plain;
  var _number = 0;
  var _lines = 1;
  var _marks = 0;
  var _lastPair = 0;

  RawText read() {
    var at = 0;
    // Codes cost no space on screen, so we also bound how many we look at.
    final end = raw.length < mostCharacters * 4
        ? raw.length
        : mostCharacters * 4;
    while (at < end && _text.length < mostCharacters && _lines <= mostLines) {
      at = _readAt(at);
    }
    final text = _text.toString();
    return RawText._(
      _lines > mostLines ? text.substring(0, text.length - 1) : text,
      _styleOf,
      _styles,
      isCut: at < raw.length,
    );
  }

  /// Reads what starts at [at] and returns where the next part starts.
  int _readAt(int at) {
    final unit = raw.codeUnitAt(at);
    if (unit < 0x20) return _readControl(unit, at + 1);
    if (unit < 0x7f) {
      _write(unit);
      return at + 1;
    }
    if (unit & 0xf800 != 0xd800) {
      if (!_isUnwanted(unit) && _fits(unit)) _write(unit);
      return at + 1;
    }
    final isPair =
        unit < 0xdc00 &&
        at + 1 < raw.length &&
        raw.codeUnitAt(at + 1) & 0xfc00 == 0xdc00;
    if (!isPair) {
      _write(0xfffd);
      return at + 1;
    }
    final low = raw.codeUnitAt(at + 1);
    final rune = 0x10000 + ((unit & 0x3ff) << 10) + (low & 0x3ff);
    final isInFlag =
        _isFlagTag(rune) && (_lastPair == 0x1f3f4 || _isFlagTag(_lastPair));
    _lastPair = isInFlag || !_isUnwanted(rune) ? rune : 0;
    if (_lastPair != 0 && _fits(rune) && _text.length + 1 < mostCharacters) {
      _write(unit);
      _write(low);
    }
    return at + 2;
  }

  int _readControl(int unit, int next) {
    switch (unit) {
      case 0x02:
        _use(_style.copyWith(bold: !_style.bold));
      case 0x1d:
        _use(_style.copyWith(italic: !_style.italic));
      case 0x1f:
        _use(_style.copyWith(underline: !_style.underline));
      case 0x1e:
        _use(_style.copyWith(strike: !_style.strike));
      case 0x11:
        _use(_style.copyWith(mono: !_style.mono));
      case 0x16:
        _use(_style.copyWith(reverse: !_style.reverse));
      case 0x0f:
        _use(RunStyle.plain);
      case 0x03:
        return _readColors(_colorNumbers, next, (text) {
          final number = int.parse(text);
          return number < ircPalette.length
              ? Color(0xff000000 | ircPalette[number])
              : null;
        });
      case 0x04:
        return _readColors(
          _hexColors,
          next,
          (text) => Color(0xff000000 | int.parse(text, radix: 16)),
        );
      case 0x09:
        _write(0x20);
      case 0x0a:
        _lines++;
        _write(0x0a);
    }
    return next;
  }

  int _readColors(RegExp pattern, int at, Color? Function(String) colorOf) {
    final match = pattern.matchAsPrefix(raw, at);
    if (match == null) {
      _use(_style.withColors(null, null));
      return at;
    }
    final fill = match[2];
    _use(
      _style.withColors(
        colorOf(match[1]!),
        fill == null ? _style.fill : colorOf(fill),
      ),
    );
    return match.end;
  }

  void _use(RunStyle style) {
    _style = style;
    final known = _numbers[style];
    if (known == null && _styles.length > _mostStyles) return;
    _number = known ?? _styles.length;
    if (known != null) return;
    _numbers[style] = _number;
    _styles.add(style);
  }

  void _write(int unit) {
    if (unit < 0x300) _marks = 0;
    _styleOf[_text.length] = _number;
    _text.writeCharCode(unit);
  }

  /// A few marks belong on a letter. A pile of them paints over the rows above.
  bool _fits(int rune) {
    if (rune < 0x300) return true;
    final isMark =
        !(rune >= 0x3100 && rune < 0xd800) &&
        _mark.hasMatch(String.fromCharCode(rune));
    _marks = isMark ? _marks + 1 : 0;
    return _marks <= _mostMarks;
  }

  /// Controls that turn the reading direction around, invisible operators and
  /// the invisible copies of letters.
  static bool _isUnwanted(int rune) =>
      (rune >= 0x7f && rune < 0xa0) ||
      (rune >= 0x2028 && rune <= 0x202e) ||
      (rune >= 0x2060 && rune <= 0x206f) ||
      rune == 0xfeff ||
      (rune >= 0xfff9 && rune <= 0xfffb) ||
      (rune >= 0xe0000 && rune <= 0xe0fff);

  /// The flags of England, Scotland and Wales are spelled with these.
  static bool _isFlagTag(int rune) => rune >= 0xe0020 && rune <= 0xe007f;
}
