import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// How much is saved, and the way to delete all of it.
class HistoryRow extends SettingRow {
  const new(super.group, super.title, this.connections, {super.words});

  final Connections connections;

  @override
  Widget build(BuildContext context) => _SavedHistory(this);
}

class _SavedHistory extends StatefulWidget {
  const new(this.row);

  final HistoryRow row;

  @override
  State<_SavedHistory> createState() => _SavedHistoryState();
}

class _SavedHistoryState extends State<_SavedHistory> {
  bool _isClearing = false;
  bool _hasFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.row.connections.measureHistory());
  }

  Future<void> _clear() async {
    final l10n = L10n.of(context);
    final connections = widget.row.connections;
    final isSure = await confirmDestructive(
      context,
      title: l10n.settingsClearHistoryTitle,
      message: l10n.settingsClearHistoryAbout,
      action: l10n.settingsClearHistory,
    );
    if (!isSure) return;
    if (mounted) setState(() => _isClearing = true);
    final isDone = await connections.clearHistory();
    if (!mounted) return;
    setState(() {
      _isClearing = false;
      _hasFailed = !isDone;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    return Column(
      children: [
        ValueListenableBuilder(
          valueListenable: widget.row.connections.historyBytes,
          builder: (context, bytes, _) => ListTile(
            title: Text(widget.row.title),
            subtitle: Text(switch (bytes) {
              null => '',
              < 1024 * 1024 => l10n.settingsHistoryUsedKb(bytes ~/ 1024),
              _ => l10n.settingsHistoryUsedMb(bytes ~/ (1024 * 1024)),
            }),
          ),
        ),
        ListTile(
          enabled: !_isClearing,
          textColor: colors.danger,
          iconColor: colors.danger,
          leading: const Icon(Icons.delete_outline_rounded),
          title: Text(l10n.settingsClearHistory),
          subtitle: _hasFailed ? Text(l10n.settingsHistoryNotCleared) : null,
          onTap: () => unawaited(_clear()),
        ),
      ],
    );
  }
}
