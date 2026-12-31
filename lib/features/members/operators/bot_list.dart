import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Lists the bots of a server that we know of. An operator sees all of them,
/// and decides which ones may serve. [onProfile] shows one, once the list is
/// gone.
void showBotList(
  BuildContext context,
  Session session,
  ValueChanged<String> onProfile,
) => unawaited(
  showObbySheet<void>(
    context,
    title: L10n.of(context).botsTitle,
    child: _BotList(session, onProfile),
  ),
);

class _BotList extends StatelessWidget {
  const new(this.session, this.onProfile);

  final Session session;
  final ValueChanged<String> onProfile;

  Future<void> _open(BuildContext context, String nick) async {
    final wantsProfile =
        !session.isOperator ||
        (await showObbySheet<bool>(
              context,
              title: shownName(nick),
              child: _BotSheet(session, nick),
            ) ??
            false);
    if (!wantsProfile || !context.mounted) return;
    Navigator.of(context).pop();
    onProfile(nick);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.state,
    builder: (context, state, _) => Column(
      children: [
        for (final Bot(:nick, :status) in state.bots)
          // An operator still hears of it until the server restarts.
          if (status != .deleted)
            ListTile(
              leading: const Icon(Icons.smart_toy_outlined),
              title: Text(shownName(nick)),
              subtitle: switch (_statusText(status, L10n.of(context))) {
                final text? => Text(text),
                null => null,
              },
              onTap: () => unawaited(_open(context, nick)),
            ),
        const SizedBox(height: 16),
      ],
    ),
  );
}

/// Null when it serves, or when the server does not say.
String? _statusText(BotStatus? status, L10n l10n) => switch (status) {
  .pending => l10n.botsPending,
  .suspended => l10n.botsSuspended,
  .active || .deleted || null => null,
};

/// What an operator does with a bot. It closes with true when the reader wants
/// to see its profile.
class _BotSheet extends StatefulWidget {
  const new(this.session, this.nick);

  final Session session;
  final String nick;

  @override
  State<_BotSheet> createState() => _BotSheetState();
}

class _BotSheetState extends State<_BotSheet> with SheetForm, Asks {
  Future<void> _change(BotChange change) =>
      attempt(() => widget.session.changeBot(widget.nick, change));

  Future<void> _delete() async {
    final l10n = L10n.of(context);
    final isSure = await confirmDestructive(
      context,
      title: l10n.botsDeleteQuestion(shownName(widget.nick)),
      message: l10n.botsDeleteAbout,
      action: l10n.botsDelete,
    );
    if (!isSure || !mounted) return;
    await _change(.delete);
    if (failure == null && mounted) closeSheet();
  }

  List<RowAction> _actionsFor(Bot bot, L10n l10n) => [
    ...switch (bot.status) {
      .pending => [
        RowAction(
          label: l10n.botsApprove,
          icon: Icons.check_circle_outline_rounded,
          onPressed: () => unawaited(_change(.approve)),
        ),
      ],
      .active => [
        RowAction(
          label: l10n.botsSuspend,
          icon: Icons.pause_circle_outline_rounded,
          onPressed: () => unawaited(_change(.suspend)),
        ),
      ],
      .suspended => [
        RowAction(
          label: l10n.botsUnsuspend,
          icon: Icons.play_circle_outline_rounded,
          onPressed: () => unawaited(_change(.unsuspend)),
        ),
      ],
      .deleted || null => const [],
    },
    if (bot.status != .deleted)
      RowAction(
        label: l10n.botsDelete,
        icon: Icons.delete_outline_rounded,
        isDanger: true,
        onPressed: () => unawaited(_delete()),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final small = Theme.of(context).textTheme.bodySmall;
    Widget line(Widget child) =>
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: child);
    return ValueListenableBuilder(
      valueListenable: widget.session.state,
      builder: (context, state, _) {
        final bot = state.bots
            .where((bot) => bot.nick == widget.nick)
            .firstOrNull;
        final about = shownStatus(bot?.realname ?? '');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (about.isNotEmpty)
              line(
                Text(
                  about,
                  textDirection: directionOfText(about),
                  textAlign: sideOf(context),
                ),
              ),
            if (_statusText(bot?.status, l10n) case final status?)
              line(Text(status, style: small)),
            if (bot != null && bot.fromConfig)
              line(Text(l10n.botsFromConfig, style: small)),
            ActionTile(
              RowAction(
                label: l10n.chatViewProfile,
                icon: Icons.person_outline_rounded,
                onPressed: () => closeSheet(true),
              ),
            ),
            if (bot != null && !bot.fromConfig)
              for (final action in _actionsFor(bot, l10n))
                ActionTile(action, isEnabled: !isWaiting),
            if (failure case final failure?) line(FailureText(failure)),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}
