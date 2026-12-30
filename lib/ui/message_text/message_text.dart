import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/code_box.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/piece_spans.dart';
import 'package:obby_mobile/ui/message_text/table_box.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const _gap = 8.0;
const _listIndent = 16.0;

/// The body of a message.
///
/// It never loads anything. What a message names is drawn by [emoji] and
/// [pictures], or stays a link.
class MessageText extends StatefulWidget {
  const new(
    this.message, {
    required this.onLink,
    this.channelAction,
    this.emoji,
    this.pictures,
    this.onShowMore,
    this.lead,
    this.tail,
    super.key,
  });

  final ParsedMessage message;

  /// Stands before the first word, like the name of who does something.
  final InlineSpan? lead;

  /// Stands after the last word.
  final InlineSpan? tail;

  /// Called for a tapped link, with the text it was shown as.
  final void Function(String address, String shownText) onLink;

  /// What a tap on a channel name does. A name without one is plain text.
  final VoidCallback? Function(String channel)? channelAction;
  final PictureBuilder? emoji;
  final PictureBuilder? pictures;

  /// Shows the rest of a message that was cut.
  final VoidCallback? onShowMore;

  @override
  State<MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<MessageText> {
  final _recognizers = <PieceTarget, TapGestureRecognizer>{};

  @override
  void didUpdateWidget(MessageText old) {
    super.didUpdateWidget(old);
    if (old.message != widget.message) _dropRecognizers();
  }

  @override
  void dispose() {
    _dropRecognizers();
    super.dispose();
  }

  void _dropRecognizers() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    final MessageText(:message, :onShowMore, :lead, :tail) = widget;
    final spans = PieceSpans(
      context: context,
      colors: ObbyColors.of(context),
      recognizerOf: (target) =>
          _recognizers.putIfAbsent(target, TapGestureRecognizer.new),
      onLink: widget.onLink,
      channelAction: widget.channelAction,
      emoji: widget.emoji,
      pictures: widget.pictures,
    );
    final blocks = message.blocks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lead != null && blocks.firstOrNull is! ProseBlock) Text.rich(lead),
        for (final (index, block) in blocks.indexed)
          Padding(
            padding: EdgeInsets.only(
              top: index == 0 || _belongTogether(blocks[index - 1], block)
                  ? 0
                  : _gap,
            ),
            child: switch (block) {
              final ProseBlock block => _Prose(
                block,
                spans: spans,
                lead: index == 0 ? lead : null,
                tail: index == blocks.length - 1 ? tail : null,
              ),
              final CodeBlock block => CodeBox(block),
              final TableBlock block => TableBox(block, spans: spans),
            },
          ),
        if (tail != null && blocks.lastOrNull is! ProseBlock) Text.rich(tail),
        if (message.isCut)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: onShowMore == null
                ? const Text('…')
                : TextButton(
                    onPressed: onShowMore,
                    child: Text(L10n.of(context).messageShowMore),
                  ),
          ),
      ],
    );
  }

  static bool _belongTogether(MessageBlock before, MessageBlock after) =>
      before is ProseBlock &&
      after is ProseBlock &&
      before.heading == 0 &&
      after.heading == 0 &&
      (before.quoteDepth > 0) == (after.quoteDepth > 0) &&
      (before.listDepth > 0) == (after.listDepth > 0);
}

class _Prose extends StatelessWidget {
  const new(
    this.block, {
    required this.spans,
    required this.lead,
    required this.tail,
  });

  final ProseBlock block;
  final PieceSpans spans;
  final InlineSpan? lead;
  final InlineSpan? tail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final style = switch (block.heading) {
      0 => theme.bodyLarge!,
      1 => theme.titleLarge!,
      _ => theme.titleMedium!,
    };
    final direction = directionOf(block.pieces) ?? Directionality.of(context);
    Widget child = Text.rich(
      TextSpan(children: [?lead, spans.build(block.pieces, style), ?tail]),
      textDirection: direction,
    );
    if (block.marker case final marker?) {
      child = Padding(
        padding: EdgeInsetsDirectional.only(
          start: _listIndent * (block.listDepth - 1),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: _listIndent),
              child: Text('$marker ', style: style),
            ),
            Expanded(child: child),
          ],
        ),
      );
    }
    for (var depth = 0; depth < block.quoteDepth; depth++) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: spans.colors.muted, width: 2),
          ),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 10),
          child: child,
        ),
      );
    }
    return Directionality(textDirection: direction, child: child);
  }
}
