import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/reorder_list.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';

@immutable
final class RowAction {
  const new({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isDanger = false,
    this.isChecked = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool isDanger;
  final bool isChecked;
}

class ActionTile extends StatelessWidget {
  const new(this.action, {this.onTap, this.isEnabled = true, super.key});

  final RowAction action;

  /// Does something else than the action alone.
  final VoidCallback? onTap;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final color = action.isDanger ? Theme.of(context).colorScheme.error : null;
    return ListTile(
      iconColor: color,
      textColor: color,
      leading: Icon(action.icon),
      title: Text(action.label),
      trailing: action.isChecked ? const Icon(Icons.check_rounded) : null,
      selected: action.isChecked,
      enabled: isEnabled,
      onTap: onTap ?? action.onPressed,
    );
  }
}

/// The ways to move the row [id] of [list] without dragging it.
List<RowAction> moveActions(
  BuildContext context,
  ReorderListState list,
  String id, {
  VoidCallback? onMoveToFolder,
}) {
  final l10n = L10n.of(context);
  return [
    if (onMoveToFolder != null)
      RowAction(
        label: l10n.reorderMoveToFolder,
        icon: Icons.drive_file_move_rounded,
        onPressed: onMoveToFolder,
      ),
    if (list.canStep(id, forward: false))
      RowAction(
        label: l10n.reorderMoveUp,
        icon: Icons.arrow_upward_rounded,
        onPressed: () => list.step(id, forward: false),
      ),
    if (list.canStep(id, forward: true))
      RowAction(
        label: l10n.reorderMoveDown,
        icon: Icons.arrow_downward_rounded,
        onPressed: () => list.step(id, forward: true),
      ),
  ];
}

/// Lists what can be done with a row. An action does nothing once the widget
/// that opened the sheet is gone, since it would act on another network.
/// [header] stands above them.
Future<void> showRowSheet(
  BuildContext opener, {
  required String title,
  required List<RowAction> actions,
  String subtitle = '',
  Widget? header,
}) => showObbySheet(
  opener,
  title: title,
  child: Builder(
    builder: (context) {
      final theme = Theme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 24, 12),
              child: Text(
                subtitle,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ?header,
          for (final action in actions)
            ActionTile(
              action,
              onTap: () {
                Navigator.of(context).pop();
                if (opener.mounted) action.onPressed();
              },
            ),
        ],
      );
    },
  ),
);
