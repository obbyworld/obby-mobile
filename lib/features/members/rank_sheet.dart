import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/features/members/member_groups.dart';
import 'package:obby_mobile/features/members/rights.dart';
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
  Future<void> _change(Rank rank, {required bool give}) {
    final _Ranks(:session, :channel, :nick) = widget;
    return attempt(
      () => session.ask(
        CommandSetMode(
          target: channel,
          modes: '${give ? '+' : '-'}${rank.mode}',
          args: [nick],
        ),
        isDone: (event) => switch (event) {
          ObbyEventModelChanged(
            change: ModelChangeMemberChanged(
              channel: final where,
              member: Member(:final person, :final prefixes),
            ),
          ) =>
            session.fold(where) == session.fold(channel) &&
                session.fold(person.nick) == session.fold(nick) &&
                prefixes.contains(rank.mark) == give,
          _ => false,
        },
        about: [channel, nick, 'MODE'],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _Ranks(:session, :channel, :nick) = widget;
    final l10n = L10n.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([session.membersOf(channel), session.state]),
      builder: (context, _) {
        final members = session.membersOf(channel).value;
        final prefixes = memberIn(members, nick, session.fold)?.prefixes ?? '';
        final ClientState(:me, :isupport) = session.state.value;
        final rights = Rights.of(
          members,
          me: me.nick,
          nick: nick,
          isupport: isupport,
          fold: session.fold,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final rank in rights.ranks)
              SwitchListTile(
                value: prefixes.contains(rank.mark),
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
