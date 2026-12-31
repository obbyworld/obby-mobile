import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/features/members/channel_settings/mask_reach.dart';
import 'package:obby_mobile/features/members/kick_sheet.dart';
import 'package:obby_mobile/features/members/rights.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/undo_bar.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Asks before [nick] can no longer join [channel], or before they can no
/// longer write in it, and then offers to undo it.
Future<void> showBanSheet(
  BuildContext context,
  Session session,
  String channel,
  String nick, {
  required bool isSilence,
}) async {
  final l10n = L10n.of(context);
  // What opened the sheet can go away while it is open.
  final app = Navigator.of(context, rootNavigator: true).context;
  final (who, where) = (shownName(nick), shownName(channel));
  String? banned;
  await showObbySheet<void>(
    context,
    title: isSilence
        ? l10n.moderationMuteTitle(who, where)
        : l10n.moderationBanTitle(who, where),
    child: _BanForm(
      session,
      channel,
      nick,
      isSilence: isSilence,
      onBanned: (mask) => banned = mask,
    ),
  );
  final mask = banned;
  if (mask == null || !app.mounted) return;
  final messenger = ScaffoldMessenger.of(app);
  showUndoBar(
    app,
    list: MediaQuery.paddingOf(app)
        .deflateRect(Offset.zero & MediaQuery.sizeOf(app)),
    message: isSilence
        ? l10n.moderationMuted(who, where)
        : l10n.moderationBanned(who, where),
    onUndo: () async {
      final (:worked, :event) = await session.changeMask(
        channel,
        'b',
        mask,
        set: false,
      );
      if (worked || !messenger.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(failureText(event, l10n))));
    },
  );
}

class _BanForm extends StatefulWidget {
  const new(
    this.session,
    this.channel,
    this.nick, {
    required this.isSilence,
    required this.onBanned,
  });

  final Session session;
  final String channel;
  final String nick;
  final bool isSilence;
  final ValueChanged<String> onBanned;

  @override
  State<_BanForm> createState() => _BanFormState();
}

class _BanFormState extends State<_BanForm> with SheetForm, Asks {
  final _reason = TextEditingController();
  late final List<Member> _members = widget.session
      .membersOf(widget.channel)
      .value;
  late final Person? _person = memberIn(
    _members,
    widget.nick,
    widget.session.fold,
  )?.person;
  late String? _account = _person?.account;
  late String? _host = _person?.host;
  late final Map<String, String?> _isupport =
      widget.session.state.value.isupport;
  late final BanKinds _kinds = .of(_isupport);

  /// The first that follows them best and hits nobody else here.
  late Reach _reach = const [Reach.account, Reach.address].firstWhere(
    (reach) =>
        _masks.containsKey(reach) &&
        _othersHit(reach).isEmpty &&
        !_mayHitMore(reach),
    orElse: () => .nick,
  );
  int? _minutes;
  late bool _kicks = !widget.isSilence;

  Map<Reach, String> get _masks =>
      masksOf(widget.nick, account: _account, host: _host, isupport: _isupport);

  @override
  void initState() {
    super.initState();
    if (_host == null) unawaited(_askWho());
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  /// The server does not tell the address of everybody unasked.
  Future<void> _askWho() async {
    final _BanForm(:session, :nick) = widget;
    final event = await session.firstEvent(
      (event) => switch (event) {
        ObbyEventModelChanged(
          change: ModelChangeWhoisReceived(nick: final who),
        ) =>
          session.fold(who) == session.fold(nick),
        _ => false,
      },
      after: () => session.send(CommandWhois(nick: nick)),
    );
    if (!mounted) return;
    if (event case ObbyEventModelChanged(
      change: ModelChangeWhoisReceived(:final whois),
    )) {
      setState(() {
        _host ??= whois?.host;
        _account ??= whois?.account;
      });
    }
  }

  /// Whether an address of somebody here is not known.
  bool _mayHitMore(Reach reach) =>
      reach == .address &&
      _members.any(
        (it) =>
            it.person.host == null &&
            widget.session.fold(it.person.nick) !=
                widget.session.fold(widget.nick),
      );

  /// Who else in the channel a ban hits.
  List<String> _othersHit(Reach reach) {
    final fold = widget.session.fold;
    bool isSame(String? one, String? other) =>
        one != null && other != null && fold(one) == fold(other);
    return [
      for (final Member(:person) in _members)
        if (!isSame(person.nick, widget.nick) &&
            switch (reach) {
              .address => isSame(person.host, _host),
              .account => isSame(person.account, _account),
              .nick => false,
            })
          person.nick,
    ];
  }

  String _spell(Reach reach) => _kinds.spell(
    _masks[reach]!,
    isSilence: widget.isSilence,
    minutes: _minutes,
  );

  Future<void> _ban() async {
    final _BanForm(:session, :channel, :nick, :onBanned) = widget;
    final mask = _spell(_reach);
    final isBanned = await attempt(
      () => session.changeMask(channel, 'b', mask, set: true),
    );
    if (!isBanned) return;
    onBanned(mask);
    if (_kicks &&
        !await attempt(() => kick(session, channel, nick, _reason.text))) {
      if (!mounted) return;
      return setState(
        () =>
            failure = L10n.of(context)
                .moderationNotKicked(shownName(nick), failure ?? ''),
      );
    }
    if (mounted) closeSheet();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return SheetColumn(
      action: widget.isSilence ? l10n.moderationMute : l10n.moderationBan,
      isDanger: true,
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: _ban,
      children: [
        RadioGroup<Reach>(
          groupValue: _reach,
          onChanged: (reach) => setState(() => _reach = reach ?? _reach),
          child: Column(
            children: [
              for (final reach in _masks.keys)
                RadioListTile(
                  value: reach,
                  contentPadding: EdgeInsets.zero,
                  title: Text(switch (reach) {
                    .address => l10n.moderationAddress,
                    .account => l10n.moderationAccount,
                    .nick => l10n.moderationNick,
                  }),
                  subtitle: _Mask(
                    _spell(reach),
                    others: _othersHit(reach),
                    mayHitMore: _mayHitMore(reach),
                  ),
                ),
            ],
          ),
        ),
        if (_kinds.isTimed)
          Wrap(
            spacing: 8,
            children: [
              for (final (minutes, name) in [
                (null, l10n.moderationForever),
                (10, l10n.moderationMinutes(10)),
                (60, l10n.moderationHours(1)),
                (24 * 60, l10n.moderationDays(1)),
                // The longest that the servers take is a bit under seven days.
                (6 * 24 * 60, l10n.moderationDays(6)),
              ])
                ChoiceChip(
                  label: Text(name, maxLines: 3, softWrap: true),
                  selected: _minutes == minutes,
                  onSelected: (_) => setState(() => _minutes = minutes),
                ),
            ],
          ),
        if (!widget.isSilence) ...[
          SwitchListTile(
            value: _kicks,
            onChanged: (kicks) => setState(() => _kicks = kicks),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.moderationKickNow),
          ),
          if (_kicks) LabeledField(_reason, label: l10n.moderationReason),
        ],
      ],
    );
  }
}

/// What goes on the list of bans, and who else it is for.
class _Mask extends StatelessWidget {
  const new(this.mask, {required this.others, required this.mayHitMore});

  final String mask;
  final List<String> others;
  final bool mayHitMore;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final style = Theme.of(context).textTheme.bodySmall!;
    final warning = style.copyWith(color: Theme.of(context).colorScheme.error);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          revealHidden(mask),
          textDirection: TextDirection.ltr,
          style: style.mono,
        ),
        if (others.isNotEmpty)
          Text(switch (firstNames(others)) {
            (final names, 0) => l10n.moderationAlsoHits(names),
            (final names, final more) => l10n.moderationAlsoHitsMore(
              names,
              more,
            ),
          }, style: warning),
        if (mayHitMore) Text(l10n.moderationMayHitMore, style: warning),
      ],
    );
  }
}
