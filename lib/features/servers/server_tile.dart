import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/servers/facet_border.dart';
import 'package:obby_mobile/features/servers/server_rail_model.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/motion.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const tileSize = 48.0;

/// The length of one place in the rail, tile and spacing together.
const railStep = 60.0;

const _morph = Duration(milliseconds: 240);

/// A tile of the rail. It sharpens into a cut stone while it is selected.
class StoneTile extends StatelessWidget {
  const new({
    required this.isSelected,
    required this.child,
    this.onTap,
    this.color,
    super.key,
  });

  final bool isSelected;
  final Color? color;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final resting = color ?? colors.raised;
    return TweenAnimationBuilder(
      tween: Tween<double>(end: isSelected ? 1 : 0),
      duration: reducesMotion(context) ? Duration.zero : _morph,
      curve: Curves.easeOutCubic,
      builder: (context, sharpness, child) => CustomPaint(
        foregroundPainter: FacetPlanesPainter(sharpness: sharpness),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: FacetBorder(sharpness: sharpness)),
          child: Material(
            animationDuration: Duration.zero,
            color: Color.lerp(resting, colors.accent, sharpness),
            child: child,
          ),
        ),
      ),
      child: SizedBox.square(
        dimension: tileSize,
        child: InkWell(onTap: onTap, child: child),
      ),
    );
  }
}

/// One server in the rail with the marks that say how it is doing.
class ServerTile extends StatelessWidget {
  const new({
    required this.server,
    required this.isSelected,
    required this.pictureBuilder,
    required this.onTap,
    super.key,
  });

  final ServerEntry server;
  final bool isSelected;
  final ServerPictureBuilder pictureBuilder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Semantics(
      button: true,
      selected: isSelected,
      label: _label(l10n),
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: server.name,
        triggerMode: TooltipTriggerMode.manual,
        child: Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              StoneTile(
                isSelected: isSelected,
                onTap: onTap,
                child: _Face(
                  server: server,
                  isSelected: isSelected,
                  pictureBuilder: pictureBuilder,
                ),
              ),
              ..._marks(context),
            ],
          ),
        ),
      ),
    );
  }

  String _label(L10n l10n) => [
    if (server.isOff) l10n.serversOff(server.name) else server.name,
    if (!server.isOff)
      ?switch (server.phase) {
        ConnectionPhase.registered => null,
        ConnectionPhase.negotiating ||
        ConnectionPhase.registering => l10n.serversConnecting,
        ConnectionPhase.disconnected => l10n.serversNotConnected,
      },
    if (server.mentions > 0)
      l10n.unreadMentions(server.mentions)
    else if (server.unread > 0)
      l10n.unreadMessages,
    if (server.hasAlert) l10n.serversAlert,
  ].join(', ');

  List<Widget> _marks(BuildContext context) {
    final colors = ObbyColors.of(context);
    return [
      if (server.hasAlert)
        PositionedDirectional(
          top: -5,
          start: -5,
          child: _Badge(
            child: Icon(Icons.error_rounded, size: 16, color: colors.danger),
          ),
        ),
      if (!isSelected && server.mentions > 0)
        PositionedDirectional(
          bottom: -5,
          end: -7,
          child: _Badge(child: _MentionCount(server.mentions)),
        )
      else if (!isSelected && server.unread > 0)
        PositionedDirectional(
          bottom: -3,
          end: -3,
          child: _Badge(
            child: Icon(Icons.circle, size: 10, color: colors.text),
          ),
        ),
      if (_linkMark(colors) case final mark?)
        PositionedDirectional(top: -5, end: -5, child: _Badge(child: mark)),
    ];
  }

  Widget? _linkMark(ObbyColors colors) => server.isOff
      ? Icon(Icons.power_settings_new_rounded, size: 16, color: colors.muted)
      : switch (server.phase) {
          ConnectionPhase.registered => null,
          ConnectionPhase.negotiating ||
          ConnectionPhase.registering => SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: colors.text,
            ),
          ),
          ConnectionPhase.disconnected => Icon(
            Icons.sync_problem_rounded,
            size: 16,
            color: colors.text,
          ),
        };
}

/// The picture or the first letter, faded while the server is not there.
class _Face extends StatelessWidget {
  const new({
    required this.server,
    required this.isSelected,
    required this.pictureBuilder,
  });

  final ServerEntry server;
  final bool isSelected;
  final ServerPictureBuilder pictureBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final isAway = server.isOff || server.phase == ConnectionPhase.disconnected;
    final letter = Center(
      child: Text(
        server.name.characters.take(1).toString().toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: Theme.of(context).textTheme.titleLarge!
            .copyWith(color: isSelected ? colors.onAccent : colors.text),
      ),
    );
    return Opacity(
      opacity: isAway && !isSelected ? 0.6 : 1,
      child: pictureBuilder(context, server.id, letter),
    );
  }
}

/// Cuts a mark out of the tile with a ring in the colour of the rail.
class _Badge extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: ObbyColors.of(context).rail,
        shape: const StadiumBorder(),
      ),
      child: Padding(padding: const EdgeInsets.all(2), child: child),
    ),
  );
}

class _MentionCount extends StatelessWidget {
  const new(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: ShapeDecoration(
        color: colors.mention,
        shape: const StadiumBorder(),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
        style: Theme.of(context).textTheme.labelSmall!
            .copyWith(color: colors.onAccent, fontWeight: FontWeight.w700),
      ),
    );
  }
}
