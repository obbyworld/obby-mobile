import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const _longestName = 60;

/// Asks for a folder name. Returns null when the reader cancels.
Future<String?> showFolderNameDialog(BuildContext context, String name) =>
    showDialog<String>(
      context: context,
      builder: (context) => _FolderNameDialog(name),
    );

class _FolderNameDialog extends StatefulWidget {
  const new(this.name);

  final String name;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final _controller = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return AlertDialog(
      title: Text(l10n.channelsFolderName),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: _longestName,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          counterText: '',
          fillColor: ObbyColors.of(context).pane,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.channelsSave)),
      ],
    );
  }
}
