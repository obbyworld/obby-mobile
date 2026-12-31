import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Asks before [nick] has to leave [channel].
void showKickSheet(
  BuildContext context,
  Session session,
  String channel,
  String nick,
) => unawaited(
  showObbySheet(
    context,
    title: L10n.of(context)
        .moderationKickTitle(shownName(nick), shownName(channel)),
    child: _KickForm(session, channel, nick),
  ),
);

/// Makes [nick] leave [channel]. They may come back.
Future<Answer> kick(
  Session session,
  String channel,
  String nick,
  String reason,
) => session.ask(
  CommandKick(
    channel: channel,
    nick: nick,
    reason: reason.trim().isEmpty ? null : reason.trim(),
  ),
  isDone: (event) => switch (event) {
    ObbyEventModelChanged(
      change: ModelChangeMemberLeft(channel: final left, nick: final who),
    ) =>
      session.fold(left) == session.fold(channel) &&
          session.fold(who) == session.fold(nick),
    _ => false,
  },
  about: [channel, nick, 'KICK'],
);

class _KickForm extends StatefulWidget {
  const new(this.session, this.channel, this.nick);

  final Session session;
  final String channel;
  final String nick;

  @override
  State<_KickForm> createState() => _KickFormState();
}

class _KickFormState extends State<_KickForm> with SheetForm, Asks {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _kick() async {
    final _KickForm(:session, :channel, :nick) = widget;
    final isGone = await attempt(
      () => kick(session, channel, nick, _reason.text),
    );
    if (isGone && mounted) closeSheet();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return SheetColumn(
      action: l10n.moderationKick,
      isDanger: true,
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: _kick,
      children: [LabeledField(_reason, label: l10n.moderationReason)],
    );
  }
}
