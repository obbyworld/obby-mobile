import 'dart:typed_data';

import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';
import 'package:obby_mobile/ui/message_text/run_style.dart';

const _bold = 1;
const _italic = 2;
const _strike = 4;

/// Not drawn: a marker, or text a label stands for.
const _hidden = 8;

/// Read already, so no later rule looks at it.
const _settled = 16;

const _longestLabel = 500;
const _mostTargets = 50;

const _backslash = 0x5c;
const _backtick = 0x60;
const _bang = 0x21;
const _openBracket = 0x5b;
const _star = 0x2a;
const _underscore = 0x5f;
const _tilde = 0x7e;

final _address = RegExp(
  r'(?:(?:https?|ircs?)://|www\.|mailto:)[^\s<>"\x00-\x1f]+',
  caseSensitive: false,
);
const _channelPrefixes = r'#$^';

final _channelName = RegExp(r'[#$^][^\s,:]+');

/// Characters that nobody sees, so two channels with them look the same. The
/// ones that choose the colour of an emoji are fine.
final _invisible = RegExp(
  r'(?![\u{fe00}-\u{fe0f}])[\p{Default_Ignorable_Code_Point}\u{2800}]',
  unicode: true,
);
final _shortcode = RegExp(':([A-Za-z0-9._-]{1,64}):');
final _title = RegExp(r' "[^"\n]{0,200}"\)');
final Set<int> _trailing = {...'.,!?;:\'")]}>'.codeUnits};
final _wordCharacter = RegExp(r'[\p{L}\p{N}_]', unicode: true);

/// Finds what is inside lines of text: links, code, emphasis, channels, names
/// and emoji.
///
/// It marks each character of the message instead of building new strings, so
/// the colours the sender chose stay on the right letters. Every rule reads
/// forward and never goes back over what it read.
class InlineParser {
  new(
    this._raw, {
    required this.readsMarkdown,
    required this.linkLabel,
    required this.names,
  });

  final RawText _raw;
  final bool readsMarkdown;
  final String? Function(String address) linkLabel;

  /// Where a highlighted name stands in the message.
  final Iterable<Match> names;

  late final _marks = Uint8List(_raw.text.length);
  late final _targetOf = Uint16List(_raw.text.length);
  final _targets = <PieceTarget?>[null];

  /// What to draw for a target when it differs from the text it covers.
  final _labels = <int, String>{};
  var _links = 0;
  var _pictures = 0;

  String get _text => _raw.text;

  List<Piece> parse(int start, int end) {
    _findLinksAndCode(start, end);
    _findWords(start, end);
    if (readsMarkdown) _findEmphasis(start, end);
    return _collect(start, end);
  }

  void _findLinksAndCode(int start, int end) {
    final unclosed = <int>{};
    var at = start;
    while (at < end) {
      final unit = _text.codeUnitAt(at);
      final next = switch (unit) {
        _backslash when readsMarkdown => _readEscape(at, end),
        _backtick when readsMarkdown => _readCode(at, end, unclosed),
        _bang || _openBracket when readsMarkdown => _readLabelled(at, end),
        _ => null,
      };
      at = next ?? _readBareLink(at, start, end) ?? at + 1;
    }
  }

  int? _readEscape(int at, int end) {
    if (at + 1 == end || !_isPunctuation(_text.codeUnitAt(at + 1))) return null;
    _marks[at] |= _hidden | _settled;
    _marks[at + 1] |= _settled;
    return at + 2;
  }

  int _readCode(int at, int end, Set<int> unclosed) {
    final open = _runEnd(at, end);
    final length = open - at;
    if (!unclosed.contains(length)) {
      for (var close = open; close < end;) {
        if (_text.codeUnitAt(close) != _backtick) {
          close++;
          continue;
        }
        final closeEnd = _runEnd(close, end);
        if (closeEnd - close == length) {
          _setCode(at, open, close, closeEnd);
          return closeEnd;
        }
        close = closeEnd;
      }
      unclosed.add(length);
    }
    return open;
  }

  void _setCode(int at, int open, int close, int end) {
    var first = open;
    var last = close;
    final isPadded =
        last - first > 2 &&
        _text.codeUnitAt(first) == 0x20 &&
        _text.codeUnitAt(last - 1) == 0x20;
    if (isPadded) {
      first++;
      last--;
    }
    _mark(at, first, _hidden | _settled);
    _mark(last, end, _hidden | _settled);
    _aim(first, last, TargetKind.code, _text.substring(first, last));
  }

  /// Reads `[label](address)` and `![description](address)`.
  int? _readLabelled(int at, int end) {
    final isPicture = _text.codeUnitAt(at) == _bang;
    final open = isPicture ? at + 1 : at;
    if (open >= end || _text.codeUnitAt(open) != _openBracket) return null;
    final labelEnd = _find(
      open + 1,
      end,
      _longestLabel,
      (unit) => unit == 0x5d,
      stops: (unit) => unit == _openBracket || unit == 0x0a,
    );
    if (labelEnd == null ||
        labelEnd + 1 >= end ||
        _text.codeUnitAt(labelEnd + 1) != 0x28) {
      return null;
    }
    final addressStart = labelEnd + 2;
    final addressEnd = _addressEnd(addressStart, end);
    if (addressEnd == addressStart) return null;
    final close = _text.startsWith(')', addressEnd)
        ? addressEnd + 1
        : _title.matchAsPrefix(_text, addressEnd)?.end;
    if (close == null || close > end) return null;

    final address = _text.substring(addressStart, addressEnd);
    final shown = _hasRoom ? linkLabel(address) : null;
    if (shown == null) return null;
    _links++;
    if (isPicture) {
      final description = _text.substring(open + 1, labelEnd).trim();
      _labels[_aim(
        at,
        close,
        _pictures++ < _mostTargets ? TargetKind.picture : TargetKind.link,
        address,
      )] = description.isEmpty
          ? shown
          : description;
      return close;
    }
    if (_text.substring(open + 1, labelEnd).trim().isEmpty) {
      _labels[_aim(at, close, TargetKind.link, address)] = shown;
      return close;
    }
    _marks[at] |= _hidden | _settled;
    _mark(labelEnd, close, _hidden | _settled);
    _aim(open + 1, labelEnd, TargetKind.link, address, isSettled: false);
    return close;
  }

  int _addressEnd(int start, int end) {
    var depth = 0;
    for (var at = start; at < end; at++) {
      final unit = _text.codeUnitAt(at);
      if (unit <= 0x20 || unit == _openBracket) return at;
      if (unit == 0x28) depth++;
      if (unit == 0x29 && depth-- == 0) return at;
    }
    return end;
  }

  int? _readBareLink(int at, int start, int end) {
    if (!const {0x68, 0x48, 0x69, 0x49, 0x77, 0x57, 0x6d, 0x4d} //
            .contains(_text.codeUnitAt(at)) ||
        (at > start && _isWord(at - 1))) {
      return null;
    }
    final match = _address.matchAsPrefix(_text, at);
    if (match == null) return null;
    final found = match.end < end ? match.end : end;
    final last = _withoutTrailing(at, found);
    final text = _text.substring(at, last);
    final address = text.toLowerCase().startsWith('www.')
        ? 'https://$text'
        : text;
    final shown = _hasRoom ? linkLabel(address) : null;
    if (shown == null) return found;
    _links++;
    _labels[_aim(at, last, TargetKind.link, address)] = shown;
    return last;
  }

  /// A link in a sentence does not own the punctuation behind it, but it owns
  /// a bracket that it opened itself.
  int _withoutTrailing(int start, int end) {
    var depth = 0;
    for (var at = start; at < end; at++) {
      final unit = _text.codeUnitAt(at);
      if (unit == 0x28) depth++;
      if (unit == 0x29) depth--;
    }
    final before = start > 0 ? _text.codeUnitAt(start - 1) : 0;
    final wrapper = '*_~'.codeUnits.contains(before) ? before : null;
    var last = end;
    while (last > start) {
      final unit = _text.codeUnitAt(last - 1);
      if (unit != wrapper && !_trailing.contains(unit)) break;
      if (unit == 0x29 && depth++ >= 0) break;
      last--;
    }
    return last;
  }

  void _findWords(int start, int end) {
    var at = start;
    while (at < end) {
      if (_marks[at] & _settled != 0 || _raw.styleAt(at).mono) {
        at++;
        continue;
      }
      at = switch (_text.codeUnitAt(at)) {
        0x23 || 0x24 || 0x5e => _readChannel(at, start, end),
        0x3a => _readShortcode(at, end),
        _ => at + 1,
      };
    }
    for (final match in names) {
      if (match.start < start || match.end > end) continue;
      final isFree = !_any(
        match.start,
        match.end,
        (at) =>
            _targetOf[at] != 0 ||
            _marks[at] & _hidden != 0 ||
            _raw.styleAt(at).mono,
      );
      if (isFree && _hasRoom) {
        _links++;
        _aim(match.start, match.end, TargetKind.name, match[0]!);
      }
    }
  }

  int _readChannel(int at, int start, int end) {
    final startsWord = at == start || ' \n([{<\'"*_~'.contains(_text[at - 1]);
    if (!startsWord || _targetOf[at] != 0) return at + 1;
    final match = _channelName.matchAsPrefix(_text, at);
    if (match == null) return at + 1;
    final next = match.end < end ? match.end : end;
    final last = _withoutTrailing(at, next);
    if (!_any(at, last, (at) => !_channelPrefixes.contains(_text[at])) ||
        _any(at, last, (at) => _marks[at] & _settled != 0) ||
        !_hasRoom) {
      return next;
    }
    final name = _text.substring(at, last);
    if (_invisible.hasMatch(name)) return next;
    _links++;
    _aim(at, last, TargetKind.channel, name);
    return next;
  }

  int _readShortcode(int at, int end) {
    final match = _shortcode.matchAsPrefix(_text, at);
    if (match == null || match.end > end || _targetOf[at] != 0) return at + 1;
    if (_pictures++ >= _mostTargets) return match.end;
    _aim(at, match.end, TargetKind.emoji, match[1]!);
    return match.end;
  }

  void _findEmphasis(int start, int end) {
    final open = <(int, int), int>{};
    var at = start;
    while (at < end) {
      final unit = _text.codeUnitAt(at);
      if (_marks[at] & _settled != 0 ||
          (unit != _star && unit != _underscore && unit != _tilde)) {
        at++;
        continue;
      }
      final next = _runEnd(at, end);
      final before = at > start && _text.codeUnitAt(at - 1) > 0x20;
      final after = next < end && _text.codeUnitAt(next) > 0x20;
      final isInWord =
          unit == _underscore &&
          before &&
          after &&
          _isWord(at - 1) &&
          _isWord(next);
      if (!isInWord && (unit != _tilde || next - at == 2)) {
        _readDelimiters(at, next, open, canClose: before, canOpen: after);
      }
      at = next;
    }
  }

  /// Pairs the delimiters of one run. [open] holds where each kind was opened,
  /// so every kind is only looked up and never searched for.
  void _readDelimiters(
    int start,
    int end,
    Map<(int, int), int> open, {
    required bool canClose,
    required bool canOpen,
  }) {
    final unit = _text.codeUnitAt(start);
    var at = start;
    while (at < end) {
      final single = open[(unit, 1)] ?? -1;
      final double = end - at >= 2 ? open[(unit, 2)] ?? -1 : -1;
      final opener = single > double ? single : double;
      if (canClose && opener >= 0 && opener < start) {
        final width = single > double ? 1 : 2;
        _setEmphasis(opener, at, width);
        open.removeWhere((_, position) => position >= opener);
        at += width;
      } else {
        final width = end - at >= 2 ? 2 : 1;
        if (canOpen) open[(unit, width)] = at;
        at += width;
      }
    }
  }

  void _setEmphasis(int opener, int closer, int width) {
    final flag = switch (_text.codeUnitAt(opener)) {
      _tilde => _strike,
      _ when width == 2 => _bold,
      _ => _italic,
    };
    _mark(opener, opener + width, _hidden | _settled);
    _mark(closer, closer + width, _hidden | _settled);
    _mark(opener + width, closer, flag);
  }

  List<Piece> _collect(int start, int end) {
    final pieces = <Piece>[];
    for (var at = start; at < end;) {
      if (_marks[at] & _hidden != 0) {
        at++;
        continue;
      }
      final label = _labels[_targetOf[at]];
      var last = at + 1;
      while (last < end &&
          (label != null || _looksLike(at, last)) &&
          _targetOf[last] == _targetOf[at]) {
        last++;
      }
      pieces.add(
        Piece(
          label ?? _text.substring(at, last),
          style: _styleAt(at),
          target: _targets[_targetOf[at]],
        ),
      );
      at = last;
    }
    return pieces;
  }

  bool _looksLike(int a, int b) =>
      _marks[a] & ~_settled == _marks[b] & ~_settled && _raw.hasSameStyle(a, b);

  RunStyle _styleAt(int at) {
    final style = _raw.styleAt(at);
    final marks = _marks[at];
    if (_targets[_targetOf[at]]?.kind == TargetKind.code) {
      return const RunStyle(mono: true);
    }
    if (marks & (_bold | _italic | _strike) == 0) return style;
    return style.copyWith(
      bold: style.bold || marks & _bold != 0,
      italic: style.italic || marks & _italic != 0,
      strike: style.strike || marks & _strike != 0,
    );
  }

  int _aim(
    int start,
    int end,
    TargetKind kind,
    String value, {
    bool isSettled = true,
  }) {
    final number = _targets.length;
    _targets.add(PieceTarget(kind, value, start: start));
    _targetOf.fillRange(start, end, number);
    if (isSettled) _mark(start, end, _settled);
    return number;
  }

  void _mark(int start, int end, int marks) {
    for (var at = start; at < end; at++) {
      _marks[at] |= marks;
    }
  }

  bool get _hasRoom => _links < _mostTargets;

  int _runEnd(int at, int end) {
    final unit = _text.codeUnitAt(at);
    var last = at + 1;
    while (last < end && _text.codeUnitAt(last) == unit) {
      last++;
    }
    return last;
  }

  int? _find(
    int start,
    int end,
    int most,
    bool Function(int unit) test, {
    required bool Function(int unit) stops,
  }) {
    for (var at = start; at < end && at - start < most; at++) {
      final unit = _text.codeUnitAt(at);
      if (test(unit)) return at;
      if (stops(unit)) return null;
    }
    return null;
  }

  bool _any(int start, int end, bool Function(int at) test) {
    for (var at = start; at < end; at++) {
      if (test(at)) return true;
    }
    return false;
  }

  bool _isWord(int at) => _wordCharacter.matchAsPrefix(_text, at) != null;

  static bool _isPunctuation(int unit) =>
      (unit > 0x20 && unit < 0x30) ||
      (unit > 0x39 && unit < 0x41) ||
      (unit > 0x5a && unit < 0x61) ||
      (unit > 0x7a && unit < 0x7f);
}
