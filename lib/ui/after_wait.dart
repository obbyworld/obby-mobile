import 'dart:async';

import 'package:flutter/widgets.dart';

/// Shows [child] only once it has been here for a while, so that what is over
/// sooner never shows.
class AfterWait extends StatefulWidget {
  const new({
    required this.child,
    this.before = const SizedBox.shrink(),
    this.wait = const Duration(seconds: 2),
    super.key,
  });

  final Widget before;
  final Widget child;
  final Duration wait;

  @override
  State<AfterWait> createState() => _AfterWaitState();
}

class _AfterWaitState extends State<AfterWait> {
  bool _isOver = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.wait, () => setState(() => _isOver = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _isOver ? widget.child : widget.before;
}
