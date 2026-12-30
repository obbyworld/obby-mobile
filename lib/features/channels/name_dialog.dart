import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Asks for the name of a folder, or with [isOnNetwork] of a channel or a
/// person, which has no spaces or commas. Returns null when the reader cancels.
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  required String action,
  String name = '',
  bool isOnNetwork = false,
}) => showDialog<String>(
  context: context,
  builder: (context) => _NameDialog(
    title: title,
    action: action,
    name: name,
    isOnNetwork: isOnNetwork,
  ),
);

class _NameDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.action,
    required this.name,
    required this.isOnNetwork,
  });

  static const _longestName = 60;

  final String title;
  final String action;
  final String name;
  final bool isOnNetwork;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: _NameDialog._longestName,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _finish(),
      autocorrect: !widget.isOnNetwork,
      enableSuggestions: !widget.isOnNetwork,
      style: widget.isOnNetwork
          ? Theme.of(context).textTheme.bodyLarge!.mono
          : null,
      inputFormatters: [
        if (widget.isOnNetwork)
          FilteringTextInputFormatter.deny(RegExp(r'[\s,\x00-\x1f\x7f]')),
      ],
      decoration: InputDecoration(
        counterText: '',
        fillColor: ObbyColors.of(context).pane,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(L10n.of(context).cancel),
      ),
      FilledButton(onPressed: _finish, child: Text(widget.action)),
    ],
  );
}
