import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The name of the network. The whole bar opens its menu.
class NetworkHeader extends StatelessWidget {
  const new({
    required this.name,
    required this.host,
    required this.isEncrypted,
    required this.phase,
    required this.onOpenMenu,
    super.key,
  });

  final String name;
  final String host;
  final bool isEncrypted;
  final ConnectionPhase phase;
  final VoidCallback? onOpenMenu;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final address = Row(
      spacing: 4,
      children: [
        if (!isEncrypted)
          Icon(
            Icons.lock_open_rounded,
            size: 14,
            color: colors.danger,
            semanticLabel: l10n.channelsNotEncrypted,
          ),
        Expanded(child: OneLine(host, style: text.bodySmall!.mono)),
      ],
    );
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
                        shownName(name),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.5),
                        style: text.titleLarge,
                      ),
                      switch (phase) {
                        ConnectionPhase.registered => address,
                        ConnectionPhase.negotiating ||
                        ConnectionPhase.registering => AfterWait(
                          before: address,
                          child: OneLine(
                            l10n.channelsConnecting,
                            style: text.bodySmall,
                          ),
                        ),
                        ConnectionPhase.disconnected => OneLine(
                          l10n.channelsNotConnected,
                          style: text.bodySmall,
                        ),
                      },
                    ],
                  ),
                ),
                if (phase == ConnectionPhase.disconnected)
                  Icon(Icons.cloud_off_rounded, size: 20, color: colors.danger),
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
    this.onSearch,
    this.onMentions,
    super.key,
  });

  final LocalUser me;
  final ConnectionPhase phase;
  final AvatarBuilder pictureBuilder;
  final int mentions;
  final VoidCallback onOpenMenu;
  final VoidCallback? onSearch;
  final VoidCallback? onMentions;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final presence = switch (phase) {
      ConnectionPhase.registered =>
        me.away == null ? Presence.online : Presence.away,
      ConnectionPhase.negotiating || ConnectionPhase.registering => null,
      ConnectionPhase.disconnected => Presence.offline,
    };
    final message = me.away ?? me.metadata['status'] ?? '';
    final status = message.isNotEmpty
        ? message
        : switch (presence) {
            Presence.online => l10n.channelsOnline,
            Presence.away => l10n.channelsAway,
            Presence.offline => l10n.channelsOffline,
            null => '',
          };
    final showsAvatar = showsPictures(context);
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
                            OneLine(shownText(status), style: text.bodySmall),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onSearch != null)
            IconButton(
              tooltip: l10n.channelsSearch,
              icon: const Icon(Icons.search_rounded),
              color: colors.muted,
              onPressed: onSearch,
            ),
          if (onMentions != null)
            IconButton(
              tooltip: mentions == 0
                  ? l10n.channelsMentions
                  : l10n.unreadMentions(mentions),
              icon: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Badge.count(
                  count: mentions,
                  maxCount: 99,
                  isLabelVisible: mentions > 0,
                  child: const Icon(Icons.alternate_email_rounded),
                ),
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
