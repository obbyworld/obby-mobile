import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/features/channels/list_marks.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The name of the network. The whole bar opens its menu.
class NetworkHeader extends StatelessWidget {
  const new({
    required this.name,
    required this.host,
    required this.phase,
    required this.onOpenMenu,
    super.key,
  });

  final String name;
  final String host;
  final ConnectionPhase phase;
  final VoidCallback onOpenMenu;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final status = switch (phase) {
      ConnectionPhase.registered => host,
      ConnectionPhase.negotiating ||
      ConnectionPhase.registering => l10n.channelsConnecting,
      ConnectionPhase.disconnected => l10n.channelsNotConnected,
    };
    return Semantics(
      button: true,
      onTapHint: l10n.channelsOpenNetworkOptions,
      child: InkWell(
        onTap: onOpenMenu,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.5),
                        style: text.titleLarge,
                      ),
                      if (status.isNotEmpty)
                        OneLine(
                          status,
                          style: phase == ConnectionPhase.registered
                              ? text.bodySmall!.mono
                              : text.bodySmall,
                        ),
                    ],
                  ),
                ),
                switch (phase) {
                  ConnectionPhase.registered => const SizedBox.shrink(),
                  ConnectionPhase.negotiating ||
                  ConnectionPhase.registering => const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  ConnectionPhase.disconnected => Icon(
                    Icons.cloud_off_rounded,
                    size: 20,
                    color: colors.danger,
                  ),
                },
                const SizedBox(width: 8),
                Icon(Icons.expand_more_rounded, color: colors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The reader's own status, with the way to search and to mentions.
class UserPanel extends StatelessWidget {
  const new({
    required this.me,
    required this.phase,
    required this.pictureBuilder,
    required this.mentions,
    required this.onOpenMenu,
    required this.onSearch,
    required this.onMentions,
    super.key,
  });

  final LocalUser me;
  final ConnectionPhase phase;
  final PictureBuilder pictureBuilder;
  final int mentions;
  final VoidCallback onOpenMenu;
  final VoidCallback onSearch;
  final VoidCallback onMentions;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final presence = switch (phase) {
      ConnectionPhase.registered =>
        me.away == null ? Presence.online : Presence.away,
      ConnectionPhase.disconnected ||
      ConnectionPhase.negotiating ||
      ConnectionPhase.registering => Presence.offline,
    };
    final message = me.away ?? me.metadata['status'] ?? '';
    final status = message.isNotEmpty
        ? message
        : switch (presence) {
            Presence.online => l10n.channelsOnline,
            Presence.away => l10n.channelsAway,
            Presence.offline => l10n.channelsOffline,
          };
    final showsAvatar = MediaQuery.textScalerOf(context).scale(1) < 1.5;
    return Material(
      color: colors.raised,
      borderRadius: BorderRadius.circular(ObbyRadius.panel),
      clipBehavior: Clip.hardEdge,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onOpenMenu,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      if (showsAvatar)
                        ExcludeSemantics(
                          child: PresenceAvatar(
                            id: me.nick,
                            name: nameOf(me),
                            presence: presence,
                            picture: (fallback) => CirclePicture(
                              builder: pictureBuilder,
                              metadata: me.metadata,
                              fallback: fallback,
                            ),
                            surface: colors.raised,
                          ),
                        ),
                      if (showsAvatar) const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            OneLine(nameOf(me), style: text.titleMedium!.mono),
                            OneLine(status, style: text.bodySmall),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: l10n.channelsSearch,
            icon: const Icon(Icons.search_rounded),
            color: colors.muted,
            onPressed: onSearch,
          ),
          IconButton(
            tooltip: mentions == 0
                ? l10n.channelsMentions
                : l10n.unreadMentions(mentions),
            icon: Badge(
              isLabelVisible: mentions > 0,
              backgroundColor: colors.mention,
              textColor: colors.onAccent,
              label: Text(
                mentions > 99 ? '99+' : '$mentions',
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.3),
              ),
              child: const Icon(Icons.alternate_email_rounded),
            ),
            color: colors.muted,
            onPressed: onMentions,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
