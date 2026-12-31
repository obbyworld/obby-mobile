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

  final String title;
  final bool isEdited;
  final bool isSaving;

  /// Null while nothing can be saved.
  final VoidCallback? onSave;

  final List<Widget> children;

  Future<void> _askToLeave(BuildContext context) async {
    if (await askToDiscard(context) && context.mounted) Navigator.pop(context);
  }

  /// Whether [title] has the room for one line beside the words of [action].
  static bool _fits(BuildContext context, String title, String action) {
    final ThemeData(:appBarTheme, :textTheme) = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String text, TextStyle? style, TextScaler scaler) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      final TextPainter(:width) = painter;
      painter.dispose();
      return width;
    }

    // The buttons at both ends and the space around the title.
    const rest = 56 + 16 + 16 + 24 + 8;
    return rest +
            widthOf(
              title,
              appBarTheme.titleTextStyle ?? textTheme.titleLarge,
              // An app bar lets its title grow no further.
              scaler.clamp(maxScaleFactor: 1.34),
            ) +
            widthOf(action, textTheme.labelLarge, scaler) <=
        MediaQuery.widthOf(context);
  }

  @override
  Widget build(BuildContext context) {
    final save = L10n.of(context).channelsSave;
    final onPressed = isEdited && !isSaving ? onSave : null;
    return PopScope(
      canPop: !isEdited,
      onPopInvokedWithResult: (hasLeft, _) {
        if (!hasLeft) unawaited(_askToLeave(context));
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, maxLines: 2, softWrap: true),
          toolbarHeight: _fits(context, title, '') ? null : 80,
          actions: [
            if (_fits(context, title, save))
              TextButton(onPressed: onPressed, child: Text(save))
            else
              IconButton(
                tooltip: save,
                onPressed: onPressed,
                icon: const Icon(Icons.check_rounded),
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
}
