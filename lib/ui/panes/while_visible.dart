import 'package:flutter/widgets.dart';

/// Leaves what [builder] built as it was while its pane is off screen, where
/// every new message would build it again.
class WhileVisible extends StatefulWidget {
  const new({required this.builder, super.key});

  final WidgetBuilder builder;

  @override
  State<WhileVisible> createState() => _WhileVisibleState();
}

class _WhileVisibleState extends State<WhileVisible> {
  Widget? _built;

  @override
  Widget build(BuildContext context) {
    if (TickerMode.valuesOf(context).enabled) _built = null;
    return _built ??= widget.builder(context);
  }
}
