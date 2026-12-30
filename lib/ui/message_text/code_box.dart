import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/message_text/code_colors.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// A code block. Long lines scroll sideways inside it.
class CodeBox extends StatelessWidget {
  const new(this.block, {super.key});

  final CodeBlock block;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final text = Theme.of(context).textTheme;
    final code = SidewaysGesture(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.fromLTRB(
          12,
          block.language == null ? 14 : 0,
          12,
          12,
        ),
        child: Text.rich(
          TextSpan(
            children: [
              for (final (:text, :role) in colorCode(
                block.code,
                block.language,
              ))
                TextSpan(
                  text: text,
                  style: TextStyle(color: _inkOf(role, colors)),
                ),
            ],
          ),
          style: text.bodyMedium!.mono,
          softWrap: false,
        ),
      ),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.raised,
          borderRadius: BorderRadius.circular(ObbyRadius.control),
        ),
        child: switch (block.language) {
          null => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: code),
              CopyButton(block.code),
            ],
          ),
          final language => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      language,
                      style: text.labelMedium!.mono,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  CopyButton(block.code),
                ],
              ),
              code,
            ],
          ),
        },
      ),
    );
  }

  static Color _inkOf(CodeRole role, ObbyColors colors) => switch (role) {
    CodeRole.plain => colors.text,
    CodeRole.comment => colors.muted,
    CodeRole.string => colors.ok,
    CodeRole.number => colors.danger,
    CodeRole.keyword => colors.accent,
  };
}
