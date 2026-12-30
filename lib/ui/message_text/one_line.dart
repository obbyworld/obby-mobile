import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';

/// Text from the network on a single line, read in its own direction and
/// aligned with the rows around it.
class OneLine extends StatelessWidget {
  const new(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    textDirection: directionOfText(text),
    textAlign: switch (Directionality.of(context)) {
      TextDirection.ltr => TextAlign.left,
      TextDirection.rtl => TextAlign.right,
    },
    style: style,
  );
}
