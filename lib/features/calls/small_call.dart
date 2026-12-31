import 'package:flutter/widgets.dart';
import 'package:obby_mobile/engine/calls/spotlight.dart';
import 'package:obby_mobile/features/calls/picture_view.dart';

/// The running call in a window with room for one picture.
class SmallCall extends StatelessWidget {
  const new(this.spotlight, {super.key});

  final Spotlight spotlight;

  @override
  Widget build(BuildContext context) => PictureView(
    key: ValueKey(spotlight.picture),
    spotlight.picture,
    waiting: const SizedBox.expand(),
    isWhole: spotlight.isScreen,
  );
}
