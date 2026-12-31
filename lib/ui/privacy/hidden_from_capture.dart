import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';

/// Keeps the whole screen out of the app switcher, and on Android out of
/// screenshots, while [child] shows a secret.
class HiddenFromCapture extends StatefulWidget {
  const new({required this.child, this.isSecretShown = true, super.key});

  final bool isSecretShown;
  final Widget child;

  @override
  State<HiddenFromCapture> createState() => _HiddenFromCaptureState();
}

class _HiddenFromCaptureState extends State<HiddenFromCapture> {
  /// Two of them can show a secret at once, as in a form with two passwords.
  static int _shown = 0;

  static void _count(int change) {
    final wasHidden = _shown > 0;
    _shown += change;
    if (_shown > 0 != wasHidden) unawaited(_tellPhone());
  }

  static Future<void> _tellPhone() async {
    try {
      await privacyChannel.invokeMethod<void>('hideFromCapture', _shown > 0);
    } on MissingPluginException {
      // A desktop has no app switcher that keeps a picture.
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.isSecretShown) _count(1);
  }

  @override
  void didUpdateWidget(HiddenFromCapture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSecretShown == oldWidget.isSecretShown) return;
    _count(widget.isSecretShown ? 1 : -1);
  }

  @override
  void dispose() {
    if (widget.isSecretShown) _count(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
