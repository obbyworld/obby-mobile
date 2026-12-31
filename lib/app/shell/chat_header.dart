import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Says which chat is open, and who is typing in it.
class ChatHeader extends StatelessWidget {
  const new({
    required TargetSummary this.target,
    required this.id,
    required this.phase,
    this.ignores = _nobody,
    this.pictures,
    this.onTap,
    this.onSearch,
    this.onMembers,
    this.onCall,
    super.key,
  }) : title = '',
       icon = null;

  /// For what is no chat.
  const new titled(this.title, {required IconData this.icon, super.key})
    : target = null,
      id = '',
      phase = .registered,
      ignores = _nobody,
      pictures = null,
      onTap = null,
      onSearch = null,
      onMembers = null,
      onCall = null;

  static bool _nobody(String nick) => false;

  /// Null when there is a [title].
  final TargetSummary? target;
  final String title;
  final IconData? icon;

  /// Gives the colour of the circle.
  final String id;

  final ConnectionPhase phase;

  /// Whose typing nobody wants to see.
  final bool Function(String nick) ignores;
  final AvatarBuilder? pictures;
  final VoidCallback? onTap;
  final VoidCallback? onSearch;
  final VoidCallback? onMembers;

  /// Joins the call of this channel.
  final VoidCallback? onCall;

  @override
  Widget build(BuildContext context) {
    final panes = PaneScope.of(context);
    final text = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Row(
        children: [
          if (!panes.listDocked) BackButton(onPressed: panes.controller.back),
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: panes.listDocked ? 16 : 4,
                    end: 16,
                  ),
                  child: Row(
                    spacing: 12,
                    children: [
                      if (showsPictures(context)) _buildPicture(context),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: OneLine(
                                target == null ? title : titleOf(target!),
                                style: text.titleMedium,
                              ),
                            ),
                            if (target case final target?)
                              _buildDetail(context, target),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onCall != null) _buildCall(context, target!),
          if (onSearch != null)
            IconButton(
              tooltip: L10n.of(context).searchMessages,
              onPressed: onSearch,
              icon: const Icon(Icons.search_rounded),
            ),
          if (onMembers != null && !panes.sideDocked)
            IconButton(
              tooltip: L10n.of(context).membersTitle,
              onPressed: onMembers,
              icon: const Icon(Icons.people_outline_rounded),
            ),
        ],
      ),
    );
  }

  Widget _buildCall(BuildContext context, TargetSummary channel) {
    final l10n = L10n.of(context);
    final name = titleOf(channel);
    return IconButton.filled(
      tooltip: channel.callKind == .stream
          ? l10n.callsJoinStream(name)
          : l10n.callsJoinVoice(name),
      onPressed: onCall,
      icon: const Icon(Icons.call_rounded),
    );
  }

  /// There is always one, so the name stays where it is when somebody starts to
  /// type.
  Widget _buildDetail(BuildContext context, TargetSummary target) {
    final l10n = L10n.of(context);
    final small = Theme.of(context).textTheme.bodySmall!;
    final detail = _detail(l10n, target);
    final typing = [
      for (final nick in target.typing)
        if (!ignores(nick)) nick,
    ];
    return switch (phase) {
      ConnectionPhase.registered when typing.isNotEmpty => Semantics(
        label: '${_typing(l10n, typing)}, $detail',
        excludeSemantics: true,
        child: OneLine(
          _typing(l10n, typing),
          style: small.copyWith(color: ObbyColors.of(context).accent),
        ),
      ),
      ConnectionPhase.registered => OneLine(detail, style: small),
      ConnectionPhase.negotiating || ConnectionPhase.registering => AfterWait(
        before: OneLine(detail, style: small),
        child: OneLine(l10n.channelsConnecting, style: small),
      ),
      ConnectionPhase.disconnected => OneLine(
        l10n.channelsNotConnected,
        style: small,
      ),
    };
  }

  String _detail(L10n l10n, TargetSummary target) => switch (detailOf(target)) {
    '' when target.memberCount > 0 => l10n.chatMembers(target.memberCount),
    '' => switch (_presence(target)) {
      Presence.online => l10n.channelsOnline,
      Presence.away => l10n.channelsAway,
      Presence.offline => l10n.channelsOffline,
      null when target.isChannel => '',
      null => l10n.channelsPrivateMessages,
    },
    final detail => detail,
  };

  Widget _buildPicture(BuildContext context) {
    final target = this.target;
    if (target == null) {
      return SizedBox.square(
        dimension: PresenceAvatar.size,
        child: Icon(icon, color: ObbyColors.of(context).muted),
      );
    }
    Widget picture(IdentityCircle fallback) => switch (pictures) {
      final builder? => CirclePicture(
        builder: builder,
        metadata: metadataOf(target),
        fallback: fallback,
      ),
      null => fallback,
    };
    return target.isChannel
        ? picture(
            IdentityCircle(
              id: id,
              size: PresenceAvatar.size,
              icon: channelIconOf(target),
            ),
          )
        : PresenceAvatar(
            id: id,
            name: titleOf(target),
            presence: _presence(target),
            surface: ObbyColors.of(context).chat,
            picture: picture,
          );
  }

  Presence? _presence(TargetSummary target) => switch (target.online) {
    _ when phase != .registered => null,
    false => .offline,
    _ when target.person?.away != null => .away,
    true => .online,
    null => null,
  };

  static String _typing(L10n l10n, List<String> nicks) {
    const most = 3;
    final names = [
      for (final nick in nicks.take(most)) '\u2068${shownName(nick)}\u2069',
    ].join(', ');
    return l10n.chatTyping(
      nicks.length,
      nicks.length > most
          ? l10n.chatNamesAndMore(nicks.length - most, names)
          : names,
    );
  }
}
