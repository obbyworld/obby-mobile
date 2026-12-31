import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Asks before a server goes away, and what happens to its saved chats.
class RemoveServer extends StatefulWidget {
  const new({
    required this.hasHistory,
    required this.action,
    required this.onRemove,
    this.note,
    this.network,
    super.key,
  });

  final bool hasHistory;
  final String action;

  /// What else goes away with it.
  final String? note;

  /// The bouncer that has to delete it first, and what it calls it.
  final ({Session bouncer, String id})? network;

  /// Says whether it worked.
  final Future<bool> Function({required bool keepsHistory}) onRemove;

  @override
  State<RemoveServer> createState() => _RemoveServerState();
}

class _RemoveServerState extends State<RemoveServer>
    with SheetForm, AccountRequests {
  bool _deletesHistory = false;

  @override
  Session get session => widget.network!.bouncer;

  Future<bool> _isDeletedBy(String id) async =>
      await ask(
        CommandManageBouncer(request: BouncerRequestDelete(id: id)),
        (event) => switch (event) {
          ObbyEventBouncerNetworkRemoved(id: final gone) => gone == id,
          // Somebody else was faster.
          ObbyEventServerReply(command: 'BOUNCER', code: 'INVALID_NETID') =>
            true,
          _ => false,
        },
      ) !=
      null;

  Future<void> _remove() async {
    setState(() => failure = null);
    if (widget.network case (bouncer: _, :final id)?
        when !await _isDeletedBy(id)) {
      return;
    }
    final isGone = await widget.onRemove(
      keepsHistory: widget.hasHistory && !_deletesHistory,
    );
    if (!mounted) return;
    if (isGone) return closeSheet();
    setState(() => failure = L10n.of(context).serverNotRemoved);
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
          if (failure case final failure?)
            Semantics(
              liveRegion: true,
              child: Text(
                failure,
                style: text.bodySmall!.copyWith(color: colors.danger),
              ),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
              foregroundColor: colors.onAccent,
            ),
            onPressed: isWaiting ? null : () => unawaited(once(_remove)),
            child: Text(widget.action),
          ),
        ],
      ),
    );
  }
}
