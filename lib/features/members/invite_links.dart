import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Whether the server makes links for us. It only does for an account.
bool offersInviteLinks(ClientState state) =>
    state.me.account != null &&
    state.caps.any((cap) => cap.name == 'obby.world/invitation');

/// Our links that let people into [channel].
class InviteLinks extends StatefulWidget {
  const new(this.session, this.channel, {super.key});

  final Session session;
  final String channel;

  @override
  State<InviteLinks> createState() => _InviteLinksState();
}

class _InviteLinksState extends State<InviteLinks> with SheetForm, Asks {
  List<Invitation>? _links;

  @override
  void initState() {
    super.initState();
    unawaited(_ask(const CommandListInviteLinks()));
  }

  /// The server tells all of our links after each change.
  Future<void> _ask(Command command) => attempt(() async {
    final answer = await widget.session.ask(
      command,
      isDone: (event) => event is ObbyEventInviteLinks,
      about: ['INVITELINK'],
    );
    if (answer.event case ObbyEventInviteLinks(:final links)) {
      final fold = widget.session.fold;
      _links = [
        for (final link in links)
          if (link.channel case final channel?
              when fold(channel) == fold(widget.channel))
            link,
      ];
    }
    return answer;
  });

  Future<void> _delete(Invitation link) async {
    final l10n = L10n.of(context);
    final isSure = await confirmDestructive(
      context,
      title: l10n.inviteLinkDelete,
      message: l10n.inviteLinkDeleteQuestion(shownName(widget.channel)),
      action: l10n.inviteLinkDelete,
    );
    if (!isSure || !mounted) return;
    await _ask(CommandDeleteInviteLink(shareId: link.shareId));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(l10n.inviteLinks, style: text.titleMedium),
          ),
          for (final link in _links ?? const <Invitation>[])
            Row(
              children: [
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: OneLine(
                      shownName(link.url),
                      style: text.bodySmall!.mono,
                    ),
                  ),
                ),
                CopyButton(link.url),
                IconButton(
                  tooltip: l10n.inviteLinkDelete,
                  onPressed: isWaiting ? null : () => _delete(link),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
          if (failure case final failure?) FailureText(failure),
          OutlinedButton.icon(
            onPressed: isWaiting
                ? null
                : () => _ask(CommandCreateInviteLink(channel: widget.channel)),
            icon: const Icon(Icons.add_link_rounded),
            label: Text(l10n.inviteLinkCreate),
          ),
        ],
      ),
    );
  }
}
