import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Copies [text] and shows for a moment that it did.
class CopyButton extends StatefulWidget {
  const new(this.text, {this.isSecret = false, super.key});

  final String text;

  /// The system then hides it from previews and other devices, and forgets it
  /// soon.
  final bool isSecret;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await (widget.isSecret
        ? privacyChannel.invokeMethod<void>('copyPrivately', widget.text)
        : Clipboard.setData(ClipboardData(text: widget.text)));
    if (!mounted) return;
    _reset?.cancel();
    setState(() {
      _reset = Timer(
        const Duration(seconds: 2),
        () => setState(() => _reset = null),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isSecret && !hasPrivacyChannel) return const SizedBox.shrink();
    final l10n = L10n.of(context);
    final isCopied = _reset != null;
    return IconButton(
      onPressed: _copy,
      tooltip: isCopied ? l10n.messageCopied : l10n.messageCopy,
      iconSize: 20,
      color: ObbyColors.of(context).muted,
      icon: Icon(isCopied ? Icons.check : Icons.copy),
    );
  }
}
