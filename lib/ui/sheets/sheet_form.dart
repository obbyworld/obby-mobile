import 'package:material_ui/material_ui.dart';

/// How a form in a sheet waits and closes itself.
mixin SheetForm<T extends StatefulWidget> on State<T> {
  bool isWaiting = false;

  /// Runs [act], and nothing else until it has ended.
  Future<void> once(Future<void> Function() act) async {
    if (isWaiting) return;
    setState(() => isWaiting = true);
    try {
      await act();
    } finally {
      if (mounted) setState(() => isWaiting = false);
    }
  }

  /// The reader may have closed the sheet already, and it still slides away.
  void closeSheet([Object? result]) {
    if (ModalRoute.of(context)!.isCurrent) Navigator.pop(context, result);
  }
}
