import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

const _duration = Duration(seconds: 5);
const _gap = 8.0;
const _widest = 400.0;

/// Shows [message] with a way to undo it, just above the end of the list that
/// covers [list] on screen. Returns what takes the bar away again.
VoidCallback showUndoBar(
  BuildContext context, {
  required Rect list,
  required String message,
  required VoidCallback onUndo,
}) {
  final screen = MediaQuery.sizeOf(context);
  final direction = Directionality.of(context);
  final start = switch (direction) {
    TextDirection.ltr => list.left,
    TextDirection.rtl => screen.width - list.right,
  };
  final messenger = ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..removeCurrentSnackBar();
  final bar = messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: _duration,
      persist: MediaQuery.accessibleNavigationOf(context),
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsetsDirectional.only(
        start: start + _gap,
        end: max(_gap, screen.width - start - _widest),
        bottom: screen.height - list.bottom + _gap,
      ).resolve(direction),
      action: SnackBarAction(
        label: L10n.of(context).reorderUndo,
        onPressed: onUndo,
      ),
    ),
  );
  var isShown = true;
  unawaited(bar.closed.then((_) => isShown = false));
  return () {
    if (isShown && messenger.mounted) bar.close();
  };
}
