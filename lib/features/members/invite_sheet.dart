import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/features/members/invite_links.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

bool _mayInvite(Session session, String channel) =>
    session.targetOf(channel).value?.mayInvite != .no;

bool _hasLinks(Session session, ServerLink? address) =>
    address != null || offersInviteLinks(session.state.value);

/// Opens the sheet, and is only there when that has something to offer.
class InviteButton extends StatelessWidget {
  const new(this.session, this.channel, {required this.address, super.key});

  final Session session;
  final String channel;
  final ValueGetter<ServerLink?> address;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([session.state, session.targetOf(channel)]),
    builder: (context, _) =>
        _mayInvite(session, channel) || _hasLinks(session, address())
        ? IconButton(
            tooltip: L10n.of(context).inviteUser,
            onPressed: () =>
                showInviteSheet(context, session, channel, address: address()),
            icon: const Icon(Icons.person_add_alt_rounded),
          )
        : const SizedBox.shrink(),
  );
}

/// Asks whom to invite to [channel], which others can reach at [address].
void showInviteSheet(
  BuildContext context,
  Session session,
  String channel, {
  required ServerLink? address,
}) => unawaited(
  showObbySheet(
    context,
    title: L10n.of(context).inviteTitle(shownName(channel)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_mayInvite(session, channel)) _InviteForm(session, channel),
        if (_hasLinks(session, address))
          InviteLinks(session, channel, address: address),
      ],
    ),
  ),
);

class _InviteForm extends StatefulWidget {
  const new(this.session, this.channel);

  final Session session;
  final String channel;

  @override
  State<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends State<_InviteForm> with SheetForm, Asks {
  final _nick = TextEditingController();
  late final ValueListenable<List<Member>> _here = widget.session.membersOf(
    widget.channel,
  );
  late final List<ValueListenable<List<Member>>> _elsewhere = [
    for (final target in widget.session.targets.value)
      if (target.isChannel && !_isHere(target.name))
        widget.session.membersOf(target.name),
  ];

  static const _mostKnown = 5;

  bool _isHere(String channel) =>
      widget.session.fold(channel) == widget.session.fold(widget.channel);

  @override
  void dispose() {
    _nick.dispose();
    super.dispose();
  }

  /// Those we chat with and those in our other channels, who are not here yet.
  List<String> _known() {
    final fold = widget.session.fold;
    final typed = fold(_nick.text);
    if (_nick.text.isEmpty) return const [];
    final here = {for (final it in _here.value) fold(it.person.nick)};
    final found = <CaseFolded, String>{};
    for (final nick
        in [
          for (final target in widget.session.targets.value)
            if (!target.isChannel) target.name,
        ].followedBy(
          _elsewhere.expand((all) => all.value).map((it) => it.person.nick),
        )) {
      final id = fold(nick);
      if (id == typed || !id.startsWith(typed) || here.contains(id)) continue;
      found[id] = nick;
      if (found.length == _mostKnown) break;
    }
    return [...found.values];
  }

  Future<void> _invite() async {
    final _InviteForm(:session, :channel) = widget;
    final nick = _nick.text;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = L10n.of(context);
    final isInvited = await attempt(() => session.invite(channel, nick));
    if (!isInvited || !mounted) return;
    closeSheet();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.inviteSent(shownName(nick), shownName(channel))),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return SheetColumn(
      action: l10n.inviteSend,
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: _invite,
      children: [
        NetworkField(
          _nick,
          label: l10n.channelsNickname,
          validator: (nick) =>
              (nick ?? '').isEmpty ? l10n.serverNickRequired : null,
        ),
        ListenableBuilder(
          listenable: Listenable.merge([_nick, _here, ..._elsewhere]),
          builder: (context, _) => Wrap(
            spacing: 8,
            children: [
              for (final nick in _known())
                ActionChip(
                  label: Text(shownName(nick)),
                  onPressed: () => _nick.text = nick,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
