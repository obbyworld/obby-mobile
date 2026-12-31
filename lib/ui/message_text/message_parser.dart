import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart' show TextDirection;
import 'package:obby_mobile/ui/message_text/inline_parser.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';

const _deepestQuote = 8;
const _deepestList = 5;
const _mostColumns = 20;
const _mostCached = 500;

final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,}) *([A-Za-z0-9_+#.-]{0,20}) *$');
final _fenceAfterText = RegExp(
  r'^[^`]*[^`\s] *(`{3,})([A-Za-z0-9_+#.-]{0,20}) *$',
);
final _quote = RegExp(r'^ {0,3}(?:> ?)*(?:> |>$)');
final _heading = RegExp(r'^(#{1,6}) +(?=\S)');
final _listItem = RegExp(r'^( *)([-*•]|\d{1,9}\.) +(?=\S)');
final _columnRule = RegExp(r'^:?-+:?$');

/// Turns the text of a message into blocks, with no HTML in between.
///
/// The work is bounded: a message longer than the limit is cut, and nothing in
/// it can nest without end. Results are kept, so a list asks again for free.
class MessageParser {
  new({
    required this.linkLabel,
    this.readsMarkdown = true,
    this.fold = _sameText,
    this.names = const [],
    this.mentions = _anywhere,
    this.mostCharacters = 4000,
    this.mostLines = 200,
  });

  /// The short form of an address, or null when it has to stay plain text.
  final String? Function(String address) linkLabel;
  final bool readsMarkdown;

  /// How the server compares names.
  final String Function(String text) fold;

  /// Our nick and the reader's own words.
  final List<String> names;

  /// Whether a word stands alone in a text.
  final bool Function(String text, String word) mentions;
  final int mostCharacters;
  final int mostLines;

  final _cache = <String, ParsedMessage>{};

  static String _sameText(String text) => text;
  static bool _anywhere(String text, String word) => true;

  ParsedMessage parse(String text) {
    final known = _cache.remove(text);
    if (known != null) return _cache[text] = known;
    if (_cache.length >= _mostCached) _cache.remove(_cache.keys.first);
    return _cache[text] = _parse(
      text,
      mostCharacters: mostCharacters,
      mostLines: mostLines,
    );
  }

  /// Reads far more of a message than a row of a chat shows.
  ParsedMessage parseWhole(String text) =>
      _parse(text, mostCharacters: 60000, mostLines: 1000);

  ParsedMessage _parse(
    String text, {
    required int mostCharacters,
    required int mostLines,
  }) {
    final raw = RawText(
      text,
      mostCharacters: mostCharacters,
      mostLines: mostLines,
    );
    final inline = InlineParser(
      raw,
      readsMarkdown: readsMarkdown,
      linkLabel: linkLabel,
      names: _namesIn(raw.text),
    );
    final blocks = _BlockReader(
      raw.text,
      inline,
      mostCells: mostCharacters ~/ 10,
      mostBoxes: mostCharacters ~/ 200,
    );
    if (readsMarkdown) {
      blocks.readMarkdown();
    } else {
      blocks.addProse(0, raw.text.length);
    }
    return ParsedMessage(blocks.blocks, isCut: raw.isCut || blocks.isCut);
  }

  /// The longest come first, since the first to take a place keeps it.
  List<Match> _namesIn(String text) {
    String foldAll(String text) => fold(text).toLowerCase();
    final folded = foldAll(text);
    if (folded.length != text.length) return const [];
    return [
      for (final name
          in names
              .map((it) => foldAll(it.trim()))
              .toSet()
              .sortedBy((it) => -it.length))
        if (name.isNotEmpty)
          for (final match in name.allMatches(folded))
            if (mentions(_withNeighbours(text, match), name)) match,
    ];
  }

  /// What is found with as much around it as tells whether it stands alone.
  static String _withNeighbours(String text, Match match) {
    final Match(:start, :end) = match;
    final before = text.startsWith('||', max(0, start - 2)) ? 2 : 1;
    final after = text.startsWith('||', end) ? 2 : 1;
    return text.substring(
      max(0, start - before),
      min(text.length, end + after),
    );
  }
}

typedef _Range = ({int start, int end});

class _BlockReader {
  new(
    this.text,
    this.inline, {
    required this.mostCells,
    required this.mostBoxes,
  }) {
    var start = 0;
    for (final line in text.split('\n')) {
      lines.add((start: start, end: start + line.length));
      start += line.length + 1;
    }
  }

  final String text;
  final InlineParser inline;
  final int mostCells;

  /// Code blocks and tables. Each scrolls on its own, which costs more to
  /// lay out than text.
  final int mostBoxes;
  final lines = <_Range>[];
  final blocks = <MessageBlock>[];
  bool isCut = false;
  var _cells = 0;

  String _line(int index) =>
      text.substring(lines[index].start, lines[index].end);

  /// Lines that read in different directions become blocks of their own.
  void addProse(int start, int end) {
    final prose = _trim(start, end);
    if (prose.start == prose.end) return;
    var from = prose.start;
    TextDirection? direction;
    for (var at = prose.start; at < prose.end;) {
      final newline = text.indexOf('\n', at);
      final lineEnd = newline < 0 || newline > prose.end ? prose.end : newline;
      final next = directionOfText(text.substring(at, lineEnd));
      if (next != null && direction != null && next != direction) {
        blocks.add(ProseBlock(inline.parse(from, at - 1)));
        from = at;
      }
      direction = next ?? direction;
      at = lineEnd + 1;
    }
    blocks.add(ProseBlock(inline.parse(from, prose.end)));
  }

  void readMarkdown() {
    int? proseStart;
    var index = 0;

    void endProse() {
      final start = proseStart;
      if (start == null) return;
      proseStart = null;
      addProse(start, lines[index - 1].end);
    }

    while (index < lines.length) {
      if (blocks.where((block) => block is! ProseBlock).length >= mostBoxes) {
        isCut = true;
        break;
      }
      final line = _line(index);
      final fence = _fence.firstMatch(line) ?? _fenceAfterText.firstMatch(line);
      if (fence != null && index + 1 < lines.length) {
        final code = _readCode(index, fence);
        if (code != null) {
          final (:block, :next) = code;
          final fenceStart = lines[index].start + line.lastIndexOf(fence[1]!);
          final hasText = !fence[0]!.trimLeft().startsWith(fence[1]!);
          if (hasText) {
            addProse(proseStart ?? lines[index].start, fenceStart);
            proseStart = null;
          } else {
            endProse();
          }
          blocks.add(block);
          index = next;
          continue;
        }
      }
      final table = _readTable(index, line);
      if (table != null) {
        endProse();
        blocks.add(table.block);
        index = table.next;
        continue;
      }
      final block = _readMarkedLine(lines[index], line);
      if (block != null) {
        endProse();
        blocks.add(block);
      } else {
        proseStart ??= lines[index].start;
      }
      index++;
    }
    endProse();
  }

  /// A fence with nothing behind it runs to the end of the message.
  ({CodeBlock block, int next})? _readCode(int index, RegExpMatch fence) {
    final mark = fence[1]!;
    final closing = RegExp('(?<!${mark[0]})${mark[0]}{${mark.length},} *\$');
    final first = lines[index + 1].start;
    CodeBlock block(int end) => CodeBlock(
      text.substring(first, end < first ? first : end),
      language: fence[2]!.isEmpty ? null : fence[2],
    );
    for (var next = index + 1; next < lines.length; next++) {
      final line = _line(next);
      final match = closing.firstMatch(line);
      if (match == null) continue;
      final before = line.substring(0, match.start);
      final end = before.trim().isEmpty
          ? lines[next].start - 1
          : lines[next].start + before.length;
      return (block: block(end), next: next + 1);
    }
    final isWholeFence = fence.pattern == _fence;
    return isWholeFence
        ? (block: block(text.length), next: lines.length)
        : null;
  }

  ProseBlock? _readMarkedLine(_Range line, String text) {
    final quote = _quote.firstMatch(text)?[0] ?? '';
    final quoteDepth = '>'.allMatches(quote).length;
    final rest = text.substring(quote.length);
    final heading = _heading.firstMatch(rest);
    final item = heading == null ? _listItem.firstMatch(rest) : null;
    if (quote.isEmpty && heading == null && item == null) return null;
    final skipped = quote.length + (heading?.end ?? item?.end ?? 0);
    final marker = item?[2];
    return ProseBlock(
      inline.parse(line.start + skipped, line.end),
      heading: heading?[1]?.length ?? 0,
      quoteDepth: quoteDepth.clamp(0, _deepestQuote),
      listDepth: item == null
          ? 0
          : (1 + item[1]!.length ~/ 2).clamp(1, _deepestList),
      marker: marker == null || marker.endsWith('.') ? marker : '•',
    );
  }

  ({TableBlock block, int next})? _readTable(int index, String header) {
    if (!header.contains('|') || index + 1 >= lines.length) return null;
    final rule = _line(index + 1);
    if (!rule.contains('|') || !rule.contains('-')) return null;
    final sides = [
      for (final (:start, :end) in _split(lines[index + 1]))
        text.substring(start, end),
    ];
    final titles = _split(lines[index]);
    if (sides.length != titles.length || !sides.every(_columnRule.hasMatch)) {
      return null;
    }
    final width = sides.length.clamp(1, _mostColumns);
    if (width < sides.length) isCut = true;

    List<List<Piece>> row(List<_Range> cells) => [
      for (var column = 0; column < width; column++)
        if (column < cells.length)
          inline.parse(cells[column].start, cells[column].end)
        else
          const [],
    ];

    final rows = [row(titles)];
    var next = index + 2;
    while (next < lines.length && _line(next).contains('|')) {
      _cells += width;
      if (_cells > mostCells) {
        isCut = true;
        next = lines.length;
        break;
      }
      rows.add(row(_split(lines[next])));
      next++;
    }
    final columns = [
      for (final side in sides.take(width))
        switch ((side.startsWith(':'), side.endsWith(':'))) {
          (true, true) => ColumnSide.center,
          (false, true) => ColumnSide.end,
          _ => ColumnSide.start,
        },
    ];
    return (block: TableBlock(columns, rows), next: next);
  }

  /// The trimmed cells of a table row. A `\|` belongs to its cell.
  List<_Range> _split(_Range line) {
    final cells = <_Range>[];
    var (:start, :end) = _trim(line.start, line.end);
    if (start < end && text[start] == '|') start++;
    if (end - 1 > start && text[end - 1] == '|' && text[end - 2] != r'\') end--;
    var cellStart = start;
    for (var at = start; at < end; at++) {
      if (text[at] != '|' || (at > start && text[at - 1] == r'\')) continue;
      cells.add(_trim(cellStart, at));
      cellStart = at + 1;
    }
    cells.add(_trim(cellStart, end));
    return cells;
  }

  /// The range without the blanks and empty lines around it.
  _Range _trim(int start, int end) {
    var first = start;
    var last = end;
    while (first < last && text.codeUnitAt(first) <= 0x20) {
      first++;
    }
    while (last > first && text.codeUnitAt(last - 1) <= 0x20) {
      last--;
    }
    return (start: first, end: last);
  }
}
