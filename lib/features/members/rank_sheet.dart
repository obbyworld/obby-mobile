import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/features/members/member_groups.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Gives [nick] ranks in [channel], and takes them away.
void showRankSheet(
  BuildContext context,
  Session session,
  String channel,
  String nick,
) => unawaited(
  showObbySheet(
    context,
    title: L10n.of(context)
        .moderationRanksTitle(shownName(nick), shownName(channel)),
    child: _Ranks(session, channel, nick),
  ),
);

class _Ranks extends StatefulWidget {
  const new(this.session, this.channel, this.nick);

  final Session session;
  final String channel;
  final String nick;

  @override
  State<_Ranks> createState() => _RanksState();
}

class _RanksState extends State<_Ranks> with SheetForm, Asks {
  Future<void> _change(RankRight rank, {required bool give}) {
    final _Ranks(:session, :channel, :nick) = widget;
    return attempt(
      () => session.confirm(
        channel,
        (id) => CommandSetMode(
          id: id,
          target: channel,
          modes: '${give ? '+' : '-'}${rank.mode}',
          args: [nick],
        ),
        about: [nick],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _Ranks(:session, :channel, :nick) = widget;
    final l10n = L10n.of(context);
    return ValueListenableBuilder(
      valueListenable: session.detailsOf(channel, nick),
      builder: (context, details, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (details case MemberDetails(:final member, :final ranks))
              for (final rank in ranks.where((it) => it.mayChange != .no))
                SwitchListTile(
                  value: member.prefixes.contains(rank.prefix),
                  onChanged: isWaiting
                      ? null
                      : (give) => unawaited(_change(rank, give: give)),
                  title: Text(rankName(rank.mode, l10n)),
                ),
            if (failure case final failure?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: FailureText(failure),
              ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}
