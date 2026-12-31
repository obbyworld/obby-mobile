import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Asks before a server goes away, and what happens to its saved chats.
class RemoveServer extends StatefulWidget {
  const new({
    required this.hasHistory,
    required this.action,
    required this.onRemove,
    this.note,
    super.key,
  });

  final bool hasHistory;
  final String action;

  /// What else goes away with it.
  final String? note;

  /// Says whether it worked.
  final Future<bool> Function({required bool keepsHistory}) onRemove;

  @override
  State<RemoveServer> createState() => _RemoveServerState();
}

class _RemoveServerState extends State<RemoveServer> {
  bool _deletesHistory = false;
  bool _isRemoving = false;
  bool _hasFailed = false;

  Future<void> _remove() async {
    setState(() {
      _isRemoving = true;
      _hasFailed = false;
    });
    final isGone = await widget.onRemove(
      keepsHistory: widget.hasHistory && !_deletesHistory,
    );
    if (!mounted) return;
    if (isGone) return Navigator.pop(context);
    setState(() {
      _isRemoving = false;
      _hasFailed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (widget.note case final note?) Text(note),
          if (widget.hasHistory) ...[
            Text(l10n.serverHistoryStays),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: .leading,
              title: Text(l10n.serverDeleteHistory),
              value: _deletesHistory,
              onChanged: (deletes) =>
                  setState(() => _deletesHistory = deletes!),
            ),
          ],
          if (_hasFailed)
            Semantics(
              liveRegion: true,
              child: Text(
                l10n.serverNotRemoved,
                style: text.bodySmall!.copyWith(color: colors.danger),
              ),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
              foregroundColor: colors.onAccent,
            ),
            onPressed: _isRemoving ? null : () => unawaited(_remove()),
            child: Text(widget.action),
          ),
        ],
      ),
    );
  }
}
