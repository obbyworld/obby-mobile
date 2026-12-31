import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/features/members/channel_settings/mask_reach.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/undo_bar.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

typedef MaskWords = ({String title, String add, String empty, String ask});

/// What to call a list of masks. A server can have others, which we only know
/// by their names.
MaskWords maskWordsOf(NamedMode list, L10n l10n) => switch (list.name) {
  'ban' => (
    title: l10n.channelSettingsBans,
    add: l10n.channelSettingsAddBan,
    empty: l10n.channelSettingsNoBans,
    ask: l10n.channelSettingsAskBan,
  ),
  'banex' => (
    title: l10n.channelSettingsExceptions,
    add: l10n.channelSettingsAddException,
    empty: l10n.channelSettingsNoExceptions,
    ask: l10n.channelSettingsAskException,
  ),
  'invex' => (
    title: l10n.channelSettingsInvitations,
    add: l10n.channelSettingsAddInvitation,
    empty: l10n.channelSettingsNoInvitations,
    ask: l10n.channelSettingsAskInvitation,
  ),
  final name => (
    title: l10n.channelSettingsMode(
      name == list.letter ? '+$name' : shownName(name),
    ),
    add: l10n.settingsAdd,
    empty: '',
    ask: '',
  ),
};

/// Whom a channel keeps out, or lets in all the same.
class MaskListPage extends StatefulWidget {
  const new(
    this.session,
    this.channel,
    this.list, {
    required this.mayChange,
    super.key,
  });

  final Session session;
  final String channel;
  final NamedMode list;
  final bool mayChange;

  @override
  State<MaskListPage> createState() => _MaskListPageState();
}

class _MaskListPageState extends State<MaskListPage> with SheetForm, Asks {
  final _typed = TextEditingController();
  late final ExtendedBans _bans = widget.session.state.value.extendedBans;

  /// Null until the server told them.
  List<ListedMask>? _masks;

  bool get _isOfBans => widget.list.name == 'ban';

  late final StreamSubscription<void> _lists;

  @override
  void initState() {
    super.initState();
    final MaskListPage(:session, :channel) = widget;
    _lists = session.events.expand((events) => events).listen((event) {
      if (event
          case ObbyEventMasksListed(
            channel: final name,
            :final mode,
            :final masks,
          )
          when mode == _letter && session.fold(name) == session.fold(channel)) {
        setState(() => _masks = masks);
      }
    });
    unawaited(attempt(() => session.listMasks(channel, _letter)));
  }

  @override
  void dispose() {
    unawaited(_lists.cancel());
    _typed.dispose();
    super.dispose();
  }

  Future<Answer> _change(String mask, {required bool set}) =>
      widget.session.changeMask(widget.channel, _letter, mask, set: set);

  String get _letter => widget.list.letter!;

  Future<void> _add() async {
    final mask = wholeMask(_typed.text);
    if (await attempt(() => _change(mask, set: true)) && mounted) {
      _typed.clear();
    }
  }

  Future<void> _remove(String mask) async {
    if (!await attempt(() => _change(mask, set: false)) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    showUndoBar(
      context,
      list: MediaQuery.paddingOf(context)
          .deflateRect(Offset.zero & MediaQuery.sizeOf(context)),
      message: L10n.of(context).channelSettingsRemoved(shownName(mask)),
      onUndo: () => unawaited(_putBack(mask, messenger)),
    );
  }

  /// The reader can have left the page since, so what went wrong shows in a
  /// bar as well.
  Future<void> _putBack(String mask, ScaffoldMessengerState messenger) async {
    if (mounted) {
      await attempt(() => _change(mask, set: true));
      return;
    }
    final (:worked, failure: why) = await _change(mask, set: true);
    if (worked || !messenger.mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(failureText(why, L10n.of(messenger.context)))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final words = maskWordsOf(widget.list, l10n);
    final masks = _masks;
    return Scaffold(
      appBar: AppBar(
        title: Text(words.title),
        bottom: isWaiting
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(vertical: 16),
              itemCount: 1 + (masks?.length ?? 0),
              itemBuilder: (context, index) => index == 0
                  ? _head(words, l10n)
                  : _row(masks![index - 1], l10n),
            ),
          ),
        ),
      ),
    );
  }

  Widget _head(MaskWords words, L10n l10n) => switch (widget.mayChange) {
    true => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SheetColumn(
        action: words.add,
        isDanger: _isOfBans,
        isWaiting: isWaiting,
        failure: failure,
        onSubmit: () => unawaited(_add()),
        children: [
          NetworkField(
            _typed,
            label: l10n.channelSettingsMask,
            validator: (mask) =>
                (mask ?? '').isEmpty ? l10n.profileRequired : null,
          ),
          if (_isOfBans)
            MaskReachView(widget.session, widget.channel, typed: _typed),
          if (_masks?.isEmpty ?? false) Text(words.empty),
        ],
      ),
    ),
    false => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: failure != null
          ? FailureText(failure!)
          : Text(switch (_masks?.isEmpty) {
              null => '',
              true => words.ask,
              false => l10n.channelSettingsReadOnly,
            }),
    ),
  };

  /// What an entry means, or null when only the mask can say it.
  String? _meaningOf(String mask, L10n l10n, {required bool isSilence}) {
    final who = switch (readMask(mask, _bans)) {
      (reach: .nick, :final who) => shownName(who),
      (reach: .address, :final who) => l10n.channelMaskAddress(shownName(who)),
      (reach: .account, :final who) => l10n.channelMaskAccount(shownName(who)),
      null => null,
    };
    return who == null
        ? null
        : switch (widget.list.name) {
            'ban' when isSilence => l10n.channelMaskMuted(who),
            'ban' => l10n.channelMaskBanned(who),
            'banex' => l10n.channelMaskExcepted(who),
            'invex' => l10n.channelMaskInvited(who),
            _ => null,
          };
  }

  Widget _row(ListedMask listed, L10n l10n) {
    final ListedMask(mask: spelled, :by, :setMs) = listed;
    final (:mask, :isSilence, :minutes) = _isOfBans
        ? readBan(spelled, _bans)
        : (mask: spelled, isSilence: false, minutes: null);
    final meaning = _meaningOf(mask, l10n, isSilence: isSilence);
    final TextTheme(:bodyLarge, :bodySmall) = Theme.of(context).textTheme;
    final rawMask = Text(
      revealHidden(spelled),
      textDirection: TextDirection.ltr,
      textAlign: technicalAlign(context),
      style: (meaning == null ? bodyLarge : bodySmall)!.mono,
    );
    final facts = [
      if (minutes != null) _durationOf(minutes, l10n),
      if (by != null)
        l10n.channelSettingsSetBy(
          '\u2068${shownName(by.split('!').first)}\u2069',
        ),
      if (setMs != null)
        MaterialLocalizations.of(context)
            .formatShortDate(DateTime.fromMillisecondsSinceEpoch(setMs)),
    ];
    return ListTile(
      title: meaning == null ? rawMask : Text(meaning),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (meaning != null)
            rawMask
          else if (isSilence)
            Text(l10n.channelSettingsMuted),
          if (facts.isNotEmpty) Text(facts.join(', '), style: bodySmall),
        ],
      ),
      trailing: widget.mayChange
          ? IconButton(
              tooltip: isSilence
                  ? l10n.channelSettingsUnmute
                  : _isOfBans
                  ? l10n.channelSettingsUnban
                  : l10n.channelSettingsRemove,
              onPressed: isWaiting ? null : () => unawaited(_remove(spelled)),
              icon: const Icon(Icons.delete_outline_rounded),
            )
          : null,
    );
  }
}

String _durationOf(int minutes, L10n l10n) => switch (minutes) {
  _ when minutes % (24 * 60) == 0 => l10n.moderationDays(minutes ~/ (24 * 60)),
  _ when minutes % 60 == 0 => l10n.moderationHours(minutes ~/ 60),
  _ => l10n.moderationMinutes(minutes),
};

/// Whom a ban would keep out of those who are here.
class MaskReachView extends StatefulWidget {
  const new(this.session, this.channel, {required this.typed, super.key});

  final Session session;
  final String channel;
  final TextEditingController typed;

  /// How long nobody types before we go through all the members.
  static const wait = Duration(milliseconds: 200);

  @override
  State<MaskReachView> createState() => _MaskReachViewState();
}

class _MaskReachViewState extends State<MaskReachView> {
  late final ValueListenable<List<Member>> _members = widget.session.membersOf(
    widget.channel,
  );
  late final _sources = Listenable.merge([widget.typed, _members]);
  Timer? _waiting;
  ({MaskReach? reach})? _found;

  @override
  void initState() {
    super.initState();
    _sources.addListener(_onChange);
    if (widget.typed.text.isNotEmpty) _onChange();
  }

  @override
  void dispose() {
    _waiting?.cancel();
    _sources.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    _waiting?.cancel();
    if (widget.typed.text.isEmpty) return setState(() => _found = null);
    _waiting = Timer(MaskReachView.wait, () {
      final mask = wholeMask(widget.typed.text);
      final reach = reachOf(mask, _members.value, widget.session.matches);
      setState(() => _found = (reach: reach));
    });
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    if (found == null) return const SizedBox.shrink();
    final (:reach) = found;
    final hits = reach?.hits ?? const [];
    final l10n = L10n.of(context);
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final style = textTheme.bodySmall!;
    final warning = style.copyWith(color: colorScheme.error);
    final mayHitMore = !(reach?.isSure ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hits.isNotEmpty)
          Text(switch (firstNames(hits)) {
            (final names, 0) => l10n.channelSettingsHits(names),
            (final names, final more) => l10n.channelSettingsHitsMore(
              names,
              more,
            ),
          }, style: warning)
        else if (!mayHitMore)
          Text(l10n.channelSettingsHitsNobody, style: style),
        if (mayHitMore) Text(l10n.moderationMayHitMore, style: warning),
      ],
    );
  }
}
