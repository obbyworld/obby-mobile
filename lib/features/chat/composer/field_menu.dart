import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// What the reader can do at the caret or with the selection of [field].
class FieldMenu extends StatefulWidget {
  const new(
    this.field, {
    required this.onFormat,
    required this.onPastePicture,
    super.key,
  });

  final EditableTextState field;

  /// Null without a selection.
  final VoidCallback? onFormat;
  final VoidCallback onPastePicture;

  @override
  State<FieldMenu> createState() => _FieldMenuState();
}

class _FieldMenuState extends State<FieldMenu> {
  bool _hasPicture = false;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    // A rebuild closes the part of the menu that has no room at first.
    if (await hasCopiedPicture() && mounted) setState(() => _hasPicture = true);
  }

  @override
  Widget build(BuildContext context) {
    final FieldMenu(:field, :onFormat, :onPastePicture) = widget;
    final texts = L10n.of(context);
    final own = [
      if (_hasPicture) (texts.composerPastePicture, onPastePicture),
      if (onFormat != null) (texts.composerFormat, onFormat),
    ];
    if (SystemContextMenu.isSupportedByField(field)) {
      return SystemContextMenu.editableText(
        editableTextState: field,
        items: [
          ...SystemContextMenu.getDefaultItems(field),
          for (final (label, act) in own)
            IOSSystemContextMenuItemCustom(title: label, onPressed: act),
        ],
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: field.contextMenuAnchors,
      buttonItems: [
        ...field.contextMenuButtonItems,
        for (final (label, act) in own)
          ContextMenuButtonItem(label: label, onPressed: act),
      ],
    );
  }
}

/// Lets the keys that paste a text paste a picture when there is no text.
class PasteAction extends Action<PasteTextIntent> {
  new(this.onPastePicture);

  final VoidCallback onPastePicture;

  @override
  Future<void> invoke(PasteTextIntent intent) async {
    // It is only known while this runs.
    final pasteText = callingAction;
    if (!await Clipboard.hasStrings() && await hasCopiedPicture()) {
      onPastePicture();
    } else {
      pasteText?.invoke(intent);
    }
  }
}
