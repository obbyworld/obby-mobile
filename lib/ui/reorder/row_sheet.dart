import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/reorder_list.dart';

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

Future<void> showRowSheet(
  BuildContext context, {
  required String title,
  required List<RowAction> actions,
  String subtitle = '',
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) =>
      _RowSheet(title: title, subtitle: subtitle, actions: actions),
);

class _RowSheet extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.actions,
  });

  final String title;
  final String subtitle;
  final List<RowAction> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(title, style: theme.textTheme.titleLarge),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
        for (final action in actions)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            iconColor: action.isDanger ? theme.colorScheme.error : null,
            textColor: action.isDanger ? theme.colorScheme.error : null,
            leading: Icon(action.icon),
            title: Text(action.label),
            trailing: action.isChecked ? const Icon(Icons.check_rounded) : null,
            selected: action.isChecked,
            onTap: () {
              Navigator.of(context).pop();
              action.onPressed();
            },
          ),
      ],
    );
  }
}
