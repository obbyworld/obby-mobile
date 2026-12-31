import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/message_text/run_style.dart';

/// A parsed message: a flat list of blocks, in reading order.
@immutable
class ParsedMessage {
  new(this.blocks, {required this.isCut});

  final List<MessageBlock> blocks;

  /// Whether the message goes on after the last block.
  final bool isCut;

  /// The words alone on one line, for a quote.
  String get oneLine => blocks
      .map(
        (block) => switch (block) {
          ProseBlock(:final pieces) => _textOf(pieces),
          CodeBlock(:final code) => code,
          TableBlock(:final rows) =>
            rows.expand((row) => row.map(_textOf)).join(' '),
        },
      )
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _textOf(List<Piece> pieces) =>
      pieces.map((piece) => piece.text).join();

  /// Every link and picture, with all of its text.
  late final Map<PieceTarget, String> links = _findLinks();

  Map<PieceTarget, String> _findLinks() {
    final links = <PieceTarget, String>{};
    for (final Piece(:target, :text) in _pieces) {
      if (target == null || !target.isLink) continue;
      links[target] = (links[target] ?? '') + text;
    }
    return links;
  }

  /// The message without the links at its end that are [isShown] beside it. It
  /// stays the same object for the same links.
  ParsedMessage withoutLastLinks(bool Function(PieceTarget link) isShown) {
    if (isCut) return this;
    PieceTarget? first;
    final kept = [...blocks];
    while (kept.isNotEmpty) {
      final block = kept.last;
      if (block is! ProseBlock) break;
      final last = block.pieces.lastIndexWhere((piece) {
        if (piece.text.trim().isEmpty) return false;
        final target = piece.target;
        if (target == null || !target.isLink || !isShown(target)) return true;
        first = target;
        return false;
      });
      kept.removeLast();
      if (last >= 0) {
        kept.add(block._until(last));
        break;
      }
    }
    return switch (first) {
      final first? => _shortened[first] ??= ParsedMessage(kept, isCut: false),
      null => this,
    };
  }

  final _shortened = <PieceTarget, ParsedMessage>{};

  Iterable<Piece> get _pieces => blocks.expand(
    (block) => switch (block) {
      ProseBlock(:final pieces) => pieces,
      CodeBlock() => const [],
      TableBlock(:final rows) => rows.expand((row) => row.expand((it) => it)),
    },
  );

  /// The address of the first link, which is what a preview is about.
  String? get firstLink => blocks
      .whereType<ProseBlock>()
      .expand((block) => block.pieces)
      .map((piece) => piece.target)
      .nonNulls
      .firstWhereOrNull((target) => target.kind == TargetKind.link)
      ?.value;
}

@immutable
sealed class MessageBlock {
  const new();
}

/// Lines of text. A quote and a list are prose with a depth, so no message
/// can nest widgets.
class ProseBlock extends MessageBlock {
  const new(
    this.pieces, {
    this.heading = 0,
    this.quoteDepth = 0,
    this.listDepth = 0,
    this.marker,
  });

  final List<Piece> pieces;

  /// 1 to 6, or 0 for plain text.
  final int heading;
  final int quoteDepth;
  final int listDepth;

  /// The bullet or the number of a list item.
  final String? marker;

  ProseBlock _until(int last) {
    final Piece(:text, :style, :target) = pieces[last];
    return ProseBlock(
      [
        ...pieces.take(last),
        Piece(text.trimRight(), style: style, target: target),
      ],
      heading: heading,
      quoteDepth: quoteDepth,
      listDepth: listDepth,
      marker: marker,
    );
  }
}

class CodeBlock extends MessageBlock {
  const new(this.code, {this.language});

  final String code;
  final String? language;
}

enum ColumnSide { start, center, end }

class TableBlock extends MessageBlock {
  const new(this.columns, this.rows);

  final List<ColumnSide> columns;

  /// The first row is the header. Every row has a cell for each column.
  final List<List<List<Piece>>> rows;
}

/// A stretch of text with one look and one meaning.
@immutable
class Piece {
  const new(this.text, {this.style = RunStyle.plain, this.target});

  final String text;
  final RunStyle style;
  final PieceTarget? target;

  @override
  bool operator ==(Object other) =>
      other is Piece &&
      other.text == text &&
      other.style == style &&
      other.target == target;

  @override
  int get hashCode => Object.hash(text, style, target);

  @override
  String toString() => 'Piece($text|$style|$target)';
}

enum TargetKind {
  /// The value is the address.
  link,

  /// The value is the address of a picture, and the text describes it.
  picture,
  channel,
  name,

  /// The value is the shortcode without its colons.
  emoji,
  code,
}

@immutable
class PieceTarget {
  const new(this.kind, this.value, {required this.start});

  final TargetKind kind;
  final String value;

  /// Where it starts in the message, so two links side by side stay two.
  final int start;

  bool get isLink => kind == TargetKind.link || kind == TargetKind.picture;

  @override
  bool operator ==(Object other) =>
      other is PieceTarget &&
      other.kind == kind &&
      other.value == value &&
      other.start == start;

  @override
  int get hashCode => Object.hash(kind, value, start);

  @override
  String toString() => '${kind.name}:$value';
}
