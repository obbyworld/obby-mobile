import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';

/// A page with a form. It asks before the reader leaves changes behind.
class EditPage extends StatelessWidget {
  const new({
    required this.title,
    required this.isEdited,
    required this.isSaving,
    required this.onSave,
    required this.children,
    super.key,
  });

  final Widget title;
  final bool isEdited;
  final bool isSaving;

  /// Null while nothing can be saved.
  final VoidCallback? onSave;

  final List<Widget> children;

  Future<void> _askToLeave(BuildContext context) async {
    if (await askToDiscard(context) && context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !isEdited,
    onPopInvokedWithResult: (hasLeft, _) {
      if (!hasLeft) unawaited(_askToLeave(context));
    },
    child: Scaffold(
      appBar: AppBar(
        title: title,
        actions: [
          TextButton(
            onPressed: isEdited && !isSaving ? onSave : null,
            child: Text(L10n.of(context).channelsSave),
          ),
          const SizedBox(width: 8),
        ],
        bottom: isSaving
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 608),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: children,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
