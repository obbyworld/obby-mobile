import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// The most characters of a name or topic we lay out on one line.
const _lineLimit = 160;

/// Text from the network on a single line, cut before it is laid out.
class OneLine extends StatelessWidget {
  const new(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text.characters.take(_lineLimit).string,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}

/// A coloured circle that stays the same for the same [id].
class IdentityCircle extends StatelessWidget {
  const new({
    required this.id,
    required this.size,
    this.icon,
    this.name = '',
    this.isDimmed = false,
    super.key,
  });

  final String id;
  final double size;
  final IconData? icon;

  /// Gives the letter when there is no [icon].
  final String name;
  final bool isDimmed;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final sum = id.codeUnits.fold(0, (sum, unit) => (sum * 31 + unit) & 0xFFFF);
    final identity = ObbyColors.identity[sum % ObbyColors.identity.length];
    final ink = isDimmed ? colors.muted : ObbyColors.onIdentity;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isDimmed ? colors.muted.withValues(alpha: 0.2) : identity,
      ),
      child: icon != null
          ? Icon(icon, size: size * 0.6, color: ink)
          : Text(
              name.characters.take(1).toString().toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: Theme.of(context).textTheme.titleMedium!
                  .copyWith(fontSize: size * 0.45, height: 1, color: ink),
            ),
    );
  }
}

/// Puts the reader's own way to load pictures into a circle.
class CirclePicture extends StatelessWidget {
  const new({
    required this.builder,
    required this.metadata,
    required this.fallback,
    super.key,
  });

  final PictureBuilder builder;
  final Map<String, String> metadata;
  final IdentityCircle fallback;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: fallback.size,
    child: ClipOval(child: builder(context, metadata, fallback)),
  );
}

/// A person's picture with their presence in the corner.
class PresenceAvatar extends StatelessWidget {
  const new({
    required this.id,
    required this.name,
    required this.presence,
    required this.surface,
    required this.picture,
    super.key,
  });

  static const size = 36.0;

  final String id;
  final String name;

  /// Null when we do not know it.
  final Presence? presence;
  final Widget Function(IdentityCircle fallback) picture;

  /// The colour behind the avatar, which cuts the dot out of the picture.
  final Color surface;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final dot = switch (presence) {
      Presence.online => (Icons.circle, colors.ok),
      Presence.away => (Icons.nightlight_round, colors.muted),
      Presence.offline => (Icons.circle_outlined, colors.muted),
      null => null,
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        picture(
          IdentityCircle(
            id: id,
            name: name,
            size: size,
            isDimmed: presence == Presence.offline,
          ),
        ),
        if (dot case (final icon, final color))
          PositionedDirectional(
            end: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: surface, shape: BoxShape.circle),
              child: Icon(icon, size: 11, color: color),
            ),
          ),
      ],
    );
  }
}

/// A count for mentions, or a dot for other unread messages.
class UnreadMark extends StatelessWidget {
  const new({required this.unread, required this.mentions, super.key});

  final int unread;
  final int mentions;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    if (mentions > 0) return ExcludeSemantics(child: MentionBadge(mentions));
    if (unread == 0) return const SizedBox.shrink();
    return Container(
      width: 8,
      height: 8,
      margin: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(color: colors.text, shape: BoxShape.circle),
    );
  }
}

class MentionBadge extends StatelessWidget {
  const new(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final style = Theme.of(context).textTheme.labelSmall!.copyWith(
      color: colors.onAccent,
      fontWeight: FontWeight.w700,
      height: 1.2,
    );
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: ShapeDecoration(
        color: colors.mention,
        shape: const StadiumBorder(),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: style,
      ),
    );
  }
}
