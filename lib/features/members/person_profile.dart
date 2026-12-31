import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/usable_commands.dart';
import 'package:obby_mobile/features/members/bot_commands.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/features/members/whois_facts.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/avatar/person_name.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Who somebody is, by their own words and by those of the server. It stays
/// with them when they change their nick.
class PersonProfile extends StatefulWidget {
  const new({
    required this.session,
    required this.nick,
    required this.pictures,
    required this.actionsFor,
    required this.onChannel,
    required this.onLink,
    required this.runnerOf,
    super.key,
  });

  final Session session;
  final String nick;
  final AvatarBuilder pictures;
  final List<RowAction> Function(String nick) actionsFor;
  final ValueChanged<String> onChannel;

  /// Asks the reader before an address opens.
  final ValueChanged<String> onLink;

  /// Writes a command of the bot [nick] for the reader to send, or null where
  /// it does not run.
  final VoidCallback? Function(String nick, BotCommand command) runnerOf;

  @override
  State<PersonProfile> createState() => _PersonProfileState();
}

class _PersonProfileState extends State<PersonProfile> {
  late String _nick = widget.nick;
  late ValueListenable<Person?> _person = _session.personOf(_nick);
  late final StreamSubscription<ObbyEvent> _events;
  Whois? _whois;

  /// Whether the server said that nobody has the nick.
  bool _isGone = false;
  bool _isAsked = false;

  Session get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _events = _session.events.expand((events) => events).listen(_onEvent);
    _session.state.addListener(_ask);
    _ask();
  }

  /// Asks the server once, as soon as we are connected.
  void _ask() {
    final ClientState(:phase, :caps) = _session.state.value;
    if (_isAsked || phase != .registered) return;
    _isAsked = true;
    _session.send(CommandWhois(nick: _nick));
    if (caps.any((cap) => cap.name == 'draft/metadata-2')) {
      _session.send(CommandFetchMetadata(targets: [_nick]));
    }
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    _session.state.removeListener(_ask);
    super.dispose();
  }

  bool _isSame(String nick) => _session.fold(nick) == _session.fold(_nick);

  /// The nick may belong to somebody else now, so what we learned goes. While
  /// we wait for an answer, that one is about whoever has the nick then.
  void _startOver() {
    if (_whois != null || _isGone) _forget();
  }

  void _forget() {
    setState(() {
      _whois = null;
      _isGone = _isAsked = false;
    });
    _ask();
  }

  void _onEvent(ObbyEvent event) {
    switch (event) {
      case ObbyEventRegistered():
        _forget();
      case ObbyEventRawLine(
            message: RawMessage(command: '401', params: [_, final nick, ...]),
          )
          when _isSame(nick):
        setState(() {
          _whois = null;
          _isGone = true;
        });
      case ObbyEventEventsLost():
        _startOver();
      case ObbyEventPresenceChanged(:final nick, :final online)
          when _isSame(nick) && online == _isGone:
        _startOver();
      case ObbyEventModelChanged(:final change):
        _onChange(change);
      case _:
    }
  }

  void _onChange(ModelChange change) {
    switch (change) {
      // The engine tells once more what it knew of somebody who is gone.
      case ModelChangeWhoisReceived(:final nick, :final whois)
          when _isSame(nick) && !_isGone:
        setState(() => _whois = whois);
      case ModelChangeNickChanged(:final from, :final to) when _isSame(from):
        setState(() {
          _nick = to;
          _person = _session.personOf(to);
        });
        // The server looks for the nick that they had when we asked.
        if (_whois == null) _forget();
      case ModelChangeNickChanged(to: final nick) ||
              ModelChangeMemberLeft(:final nick) ||
              ModelChangeMessageAdded(
                message: ChatMessage(
                  sender: final nick,
                  kind: MessageKindJoin(),
                  historical: false,
                ),
              )
          when _isSame(nick):
        _startOver();
      case ModelChangeMemberChanged(member: Member(:final person)) ||
              ModelChangePersonChanged(:final person)
          when _isSame(person.nick) && person.account != _whois?.account:
        _startOver();
      case _:
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_person, _session.state, _session.targets]),
    builder: (context, _) => _buildAll(context),
  );

  Widget _buildAll(BuildContext context) {
    final ClientState(:me, :phase, :bots) = _session.state.value;
    final person = _person.value;
    final whois = _whois;
    final isOwn = _isSame(me.nick);
    final metadata = isOwn ? me.metadata : person?.metadata ?? const {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(
          id: _session.fold(_nick),
          nick: shownName(_nick),
          metadata: metadata,
          pictures: widget.pictures,
          account: person?.account ?? whois?.account,
          fold: _session.fold,
          isOwn: isOwn,
          isBot: person?.bot ?? false,
          isOperator: (person?.operator ?? false) || whois?.operator != null,
          away: isOwn ? me.away : person?.away ?? whois?.away,
          presence: phase != .registered
              ? null
              : _isGone
              ? .offline
              : (person?.away ?? whois?.away) != null
              ? .away
              : person == null && whois == null
              ? null
              : .online,
        ),
        if (metadata['homepage'] case final homepage?)
          if (ChatLink.parse(homepage) case WebLink(
            :final address,
            :final label,
          ))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: TextButton.icon(
                  onPressed: () => widget.onLink(address),
                  icon: const Icon(Icons.link_rounded),
                  label: OneLine(label),
                ),
              ),
            ),
        for (final action in widget.actionsFor(_nick)) ActionTile(action),
        for (final Bot(:nick, usableCommands: commands) in bots)
          if (_isSame(nick) && commands.isNotEmpty)
            BotCommands(
              commands,
              runnerOf: (command) => widget.runnerOf(nick, command),
            ),
        const Divider(height: 16),
        PersonFacts(
          person: person,
          whois: whois,
          pronouns: metadata['pronouns'],
        ),
        if (whois != null && whois.channels.isNotEmpty)
          _Channels(whois.channels, _session, onOpen: widget.onChannel),
        if (whois != null)
          for (final (index, session) in whois.sessions.indexed)
            SessionFacts(
              session,
              number: whois.sessions.length > 1 ? index + 1 : null,
            ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _Head extends StatelessWidget {
  const new({
    required this.id,
    required this.nick,
    required this.metadata,
    required this.pictures,
    required this.account,
    required this.fold,
    required this.isOwn,
    required this.isBot,
    required this.isOperator,
    required this.away,
    required this.presence,
  });

  final String id;
  final String nick;
  final Map<String, String> metadata;
  final AvatarBuilder pictures;
  final String? account;
  final CaseFolded Function(String) fold;
  final bool isOwn;
  final bool isBot;
  final bool isOperator;
  final String? away;
  final Presence? presence;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final name = displayNameIn(metadata) ?? nick;
    final said = [away, metadata['status']]
        .map((words) => shownStatus(words ?? ''))
        .where((words) => words.isNotEmpty);
    // They are about the nick, and not about the name somebody gave themselves.
    final badges = PersonBadges(
      isVerified: account != null && fold(account!) == fold(nick),
      isBot: isBot,
      isOperator: isOperator,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        spacing: 16,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showsPictures(context))
            ExcludeSemantics(
              child: CirclePicture(
                builder: pictures,
                metadata: metadata,
                fallback: IdentityCircle(id: id, name: name, size: 72),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textDirection: directionOfText(name),
                        textAlign: sideOf(context),
                        style: nameStyleOf(
                          context,
                          id: id,
                          chose: metadata['color'],
                          surface: ObbyColors.of(context).pane,
                        ).copyWith(fontSize: text.titleLarge!.fontSize),
                      ),
                    ),
                    if (name == nick) badges,
                  ],
                ),
                if (name != nick)
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        nick,
                        textDirection: directionOfText(nick),
                        textAlign: sideOf(context),
                        style: text.bodyMedium!.mono,
                      ),
                      badges,
                    ],
                  ),
                if (isOwn) Text(l10n.personSelf, style: text.bodySmall),
                if (presence case final presence?)
                  _Presence(presence, style: text.bodySmall!),
                for (final words in said)
                  Text(
                    words,
                    textDirection: directionOfText(words),
                    textAlign: sideOf(context),
                    style: text.bodyMedium,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Presence extends StatelessWidget {
  const new(this.presence, {required this.style});

  final Presence presence;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    final (icon, color, text) = switch (presence) {
      .online => (Icons.circle, colors.ok, l10n.channelsOnline),
      .away => (Icons.nightlight_round, colors.muted, l10n.channelsAway),
      .offline => (Icons.circle_outlined, colors.muted, l10n.channelsOffline),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Icon(icon, size: 11, color: color),
        Flexible(child: Text(text, style: style)),
      ],
    );
  }
}

/// Where they are, with the channels that we share first.
class _Channels extends StatelessWidget {
  const new(this.names, this.session, {required this.onOpen});

  static const _most = 100;

  /// With the marks of their ranks, as in `@#tea`.
  final List<String> names;
  final Session session;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final joined = {
      for (final target in session.targets.value)
        if (target.isChannel) session.fold(target.name),
    };
    final (shared, others) = (<String>[], <String>[]);
    for (final entry in names.take(_most)) {
      final name = channelIn(
        entry,
        marks: session.state.value.isupport['PREFIX'] ?? '@+',
        isChannel: session.isChannel,
      );
      (joined.contains(session.fold(name)) ? shared : others).add(name);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FactsTitle(L10n.of(context).personChannels),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final name in shared.followedBy(others))
                ActionChip(
                  avatar: shared.contains(name)
                      ? const Icon(Icons.check_rounded)
                      : null,
                  label: OneLine(shownName(name)),
                  onPressed: () => onOpen(name),
                ),
            ],
          ),
          if (names.length > _most)
            Text(
              L10n.of(context).personMoreChannels(names.length - _most),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
