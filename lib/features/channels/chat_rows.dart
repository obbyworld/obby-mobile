import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/channel_list_rows.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/features/channels/list_marks.dart';
import 'package:obby_mobile/features/channels/list_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_list.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// A channel or a private chat, the row the whole list is about.
class ChatRow extends StatelessWidget {
  const new({
    required this.rows,
    required this.id,
    required this.phase,
    required this.pictureBuilder,
    required this.onTap,
    required this.onOptions,
    super.key,
  });

  final ChannelListRows rows;
  final CaseFolded id;
  final RowPhase phase;
  final AvatarBuilder pictureBuilder;
  final VoidCallback onTap;
  final VoidCallback onOptions;

  TargetSummary get _target => rows.channels[id] ?? rows.directs[id]!;
  bool get _isSelected => id == rows.model.selectedId;
  bool get _isMuted => rows.model.muted.contains(id);

  /// Nothing here is live while the network is not connected.
  bool get _isDimmed => rows.model.phase == ConnectionPhase.disconnected;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final muted = ObbyColors.of(context).muted;
    final target = _target;
    final callers = _isDimmed ? const <VoiceParticipant>[] : rows.callers(id);
    final detail = rows.detail(id);
    final realName = realNameOf(target);
    final (:unread, :mentions) = rows.unreadOf(id);
    final hasUnread = unread > 0 || mentions > 0;
    final isStrong = hasUnread && !_isMuted;
    final hasDraft = !_isSelected && rows.model.drafts.contains(id);
    return ListRow(
      phase: phase,
      isSelected: _isSelected,
      isInFolder: target.isChannel && rows.order.folderOf(id) != null,
      onTap: onTap,
      semanticsLabel: spokenLabel(
        l10n,
        [
          titleOf(target),
          if (rows.isLocked(id)) l10n.channelsNeedsKey,
          if (!target.isChannel) _spokenPresence(l10n),
          if (callers.isEmpty)
            detail
          else ...[
            ?realName,
            l10n.channelsInCall(callers.length),
          ],
          if (hasDraft) l10n.channelsDraft,
        ],
        unread: unread,
        mentions: mentions,
        isMuted: _isMuted,
      ),
      leading: target.isChannel
          ? _channelIcon(isQuiet: !isStrong)
          : _avatar(context),
      trailing: [
        if (rows.model.pinned.contains(id) && !target.isChannel)
          Icon(Icons.push_pin_outlined, size: 18, color: muted),
        if (hasDraft) Icon(Icons.edit_outlined, size: 18, color: muted),
        if (_isSelected)
          RowOptionsButton(onPressed: onOptions)
        else if (hasUnread)
          UnreadMark(unread: unread, mentions: mentions),
      ],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OneLine(
            titleOf(target),
            style: _nameStyle(
              context,
              isStrong: _isSelected || isStrong,
              isDimmed: _isDimmed,
            ),
          ),
          Row(
            spacing: 4,
            children: [
              if (rows.isLocked(id))
                Icon(Icons.lock_outline_rounded, size: 14, color: muted),
              if (_isMuted)
                Icon(Icons.notifications_off_outlined, size: 14, color: muted),
              if (callers.isNotEmpty)
                Expanded(
                  child: _Callers(
                    callers,
                    realName: realName,
                    picture: _callerPicture,
                  ),
                )
              else if (detail.isNotEmpty)
                Expanded(child: OneLine(detail, style: text.bodySmall)),
            ],
          ),
        ],
      ),
    );
  }

  String _spokenPresence(L10n l10n) => switch (_presence) {
    Presence.online => l10n.channelsOnline,
    Presence.away => l10n.channelsAway,
    Presence.offline => l10n.channelsOffline,
    null => '',
  };

  Presence? get _presence => _isDimmed ? Presence.offline : rows.presence(id);

  Widget _channelIcon({required bool isQuiet}) {
    final fallback = IdentityCircle(
      id: id,
      size: PresenceAvatar.size,
      isDimmed: _isDimmed,
      isQuiet: isQuiet,
      icon: channelIconOf(_target),
    );
    return _isDimmed ? fallback : _picture(metadataOf(_target), fallback);
  }

  Widget _avatar(BuildContext context) {
    final colors = ObbyColors.of(context);
    return PresenceAvatar(
      id: id,
      name: titleOf(_target),
      presence: _presence,
      surface: _isSelected || phase == RowPhase.lifted
          ? colors.raised
          : colors.pane,
      picture: (fallback) => _picture(metadataOf(_target), fallback),
    );
  }

  Widget _callerPicture(VoiceParticipant caller, IdentityCircle fallback) =>
      _picture(
        rows.personOf(rows.model.fold(caller.nick))?.metadata ?? const {},
        fallback,
      );

  Widget _picture(Map<String, String> metadata, IdentityCircle fallback) =>
      CirclePicture(
        builder: pictureBuilder,
        metadata: metadata,
        fallback: fallback,
      );
}

class FolderRow extends StatelessWidget {
  const new({
    required this.folder,
    required this.isOpen,
    required this.total,
    required this.phase,
    required this.onTap,
    required this.onOptions,
    super.key,
  });

  final OrderFolder folder;
  final bool isOpen;

  /// What its channels have together, shown while they are hidden.
  final Unread total;
  final RowPhase phase;
  final VoidCallback onTap;
  final VoidCallback onOptions;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final hasUnread = !isOpen && (total.unread > 0 || total.mentions > 0);
    final takesDrop = phase == RowPhase.receiving;
    return Semantics(
      expanded: isOpen,
      child: ListRow(
        phase: phase,
        onTap: onTap,
        semanticsLabel: spokenLabel(
          L10n.of(context),
          [folder.name],
          unread: isOpen ? 0 : total.unread,
          mentions: isOpen ? 0 : total.mentions,
        ),
        leading: Icon(
          isOpen || takesDrop
              ? Icons.folder_open_rounded
              : Icons.folder_rounded,
          size: 20,
          color: takesDrop ? colors.accent : colors.muted,
        ),
        trailing: [
          if (hasUnread)
            UnreadMark(unread: total.unread, mentions: total.mentions),
          RowOptionsButton(onPressed: onOptions),
        ],
        child: _FoldLabel(
          folder.name,
          isOpen: isOpen,
          isStrong: hasUnread || takesDrop,
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const new({
    required this.title,
    required this.addLabel,
    required this.onAdd,
    this.isOpen,
    this.onToggle,
    super.key,
  });

  final String title;
  final String addLabel;
  final VoidCallback onAdd;

  /// Null for a section that never closes.
  final bool? isOpen;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    expanded: isOpen,
    child: InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
        child: Row(
          children: [
            Expanded(
              child: isOpen == null
                  ? OneLine(
                      title,
                      style: Theme.of(context).textTheme.titleSmall,
                    )
                  : _FoldLabel(title, isOpen: isOpen!),
            ),
            IconButton(
              tooltip: addLabel,
              icon: const Icon(Icons.add_rounded),
              color: ObbyColors.of(context).muted,
              onPressed: onAdd,
            ),
          ],
        ),
      ),
    ),
  );
}

class NoticesRow extends StatelessWidget {
  const new({
    required this.isNew,
    required this.hasAlerts,
    required this.isSelected,
    required this.onTap,
    super.key,
  });

  final bool isNew;
  final bool hasAlerts;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    final isQuiet = !isNew && !hasAlerts && !isSelected;
    return ListRow(
      phase: RowPhase.resting,
      isSelected: isSelected,
      onTap: onTap,
      semanticsLabel: spokenLabel(l10n, [
        l10n.channelsNotices,
        if (hasAlerts) l10n.channelsAlerts,
      ], unread: isNew ? 1 : 0),
      leading: SizedBox.square(
        dimension: PresenceAvatar.size,
        child: Icon(
          hasAlerts ? Icons.error_outline_rounded : Icons.dns_outlined,
          color: hasAlerts ? colors.danger : colors.muted,
        ),
      ),
      trailing: [
        if (!isSelected && isNew) const UnreadMark(unread: 1, mentions: 0),
      ],
      child: OneLine(
        l10n.channelsNotices,
        style: Theme.of(context).textTheme.titleMedium!.copyWith(
          fontWeight: isQuiet ? FontWeight.w400 : null,
          color: isQuiet ? colors.muted : null,
        ),
      ),
    );
  }
}

TextStyle _nameStyle(
  BuildContext context, {
  required bool isStrong,
  required bool isDimmed,
}) {
  final style = Theme.of(context).textTheme.titleMedium!.mono;
  return isStrong && !isDimmed
      ? style
      : style.copyWith(
          fontWeight: FontWeight.w400,
          color: ObbyColors.of(context).muted,
        );
}

class _FoldLabel extends StatelessWidget {
  const new(this.text, {required this.isOpen, this.isStrong = false});

  final String text;
  final bool isOpen;
  final bool isStrong;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Row(
      children: [
        Flexible(
          child: OneLine(
            text,
            style: Theme.of(context).textTheme.titleSmall!
                .copyWith(color: isStrong ? colors.text : null),
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          isOpen ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
          size: 20,
          color: colors.muted,
        ),
      ],
    );
  }
}

/// The people in a call: a few faces, then their names.
class _Callers extends StatelessWidget {
  const new(this.callers, {required this.realName, required this.picture});

  static const _faces = 3;
  static const _faceSize = 16.0;
  static const _faceStep = 11.0;

  final List<VoiceParticipant> callers;
  final String? realName;
  final Widget Function(VoiceParticipant caller, IdentityCircle fallback)
  picture;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final faces = callers.take(_faces).toList();
    final nicks = callers
        .take(12)
        .map((caller) => shownName(caller.nick))
        .join(', ');
    return Row(
      children: [
        SizedBox(
          width: _faceSize + _faceStep * (faces.length - 1),
          height: _faceSize,
          child: Stack(
            children: [
              for (final (index, caller) in faces.indexed)
                PositionedDirectional(
                  start: index * _faceStep,
                  child: picture(
                    caller,
                    IdentityCircle(
                      id: caller.nick,
                      name: caller.nick,
                      size: _faceSize,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OneLine(
            [?realName, nicks].join(' · '),
            style: Theme.of(context).textTheme.bodySmall!.mono
                .copyWith(color: colors.ok),
          ),
        ),
      ],
    );
  }
}
