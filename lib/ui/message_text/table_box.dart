import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/piece_spans.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const _widestColumn = 280.0;

/// A table. A wide one scrolls sideways inside its own box.
class TableBox extends StatelessWidget {
  const new(this.block, {required this.spans, super.key});

  final TableBlock block;
  final PieceSpans spans;

  @override
  Widget build(BuildContext context) {
    final body = Theme.of(context).textTheme.bodyMedium!;
    final title = body.copyWith(fontWeight: FontWeight.w600);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: MinColumnWidth(
            const IntrinsicColumnWidth(),
            FixedColumnWidth(
              MediaQuery.textScalerOf(context).scale(_widestColumn),
            ),
          ),
          border: TableBorder.all(
            color: ObbyColors.of(context).muted,
            borderRadius: BorderRadius.circular(ObbyRadius.control),
          ),
          children: [
            for (final (index, row) in block.rows.indexed)
              TableRow(
                children: [
                  for (final (column, cell) in row.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text.rich(
                        spans.build(cell, index == 0 ? title : body),
                        textAlign: switch (block.columns[column]) {
                          ColumnSide.start => TextAlign.start,
                          ColumnSide.center => TextAlign.center,
                          ColumnSide.end => TextAlign.end,
                        },
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
