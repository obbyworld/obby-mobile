import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/servers/facet_border.dart';
import 'package:obby_mobile/features/servers/server_rail_model.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/theme/motion.dart';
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
    super.key,
  });

  final bool isSelected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return TweenAnimationBuilder(
      tween: Tween<double>(end: isSelected ? 1 : 0),
      duration: reducesMotion(context) ? Duration.zero : _morph,
      curve: Curves.easeOutCubic,
      builder: (context, sharpness, child) => CustomPaint(
        foregroundPainter: FacetPlanesPainter(sharpness: sharpness),
        child: ClipPath(
          clipper: FacetClipper(sharpness: sharpness),
          child: Material(
            animationDuration: Duration.zero,
            color: Color.lerp(colors.raised, colors.accent, sharpness),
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
    final name = shownName(server.name);
    return Semantics(
      button: true,
      selected: isSelected,
      label: _label(l10n, name),
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: name,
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

  String _label(L10n l10n, String name) => [
    if (server.isOff) l10n.serversOff(name) else name,
    if (!server.isOff)
      ?switch (server.phase) {
        ConnectionPhase.registered => null,
        ConnectionPhase.negotiating ||
        ConnectionPhase.registering => l10n.channelsConnecting,
        ConnectionPhase.disconnected => l10n.channelsNotConnected,
      },
    if (server.mentions > 0)
      l10n.unreadMentions(server.mentions)
    else if (server.unread > 0)
      l10n.unreadMessages,
    if (server.hasAlert) l10n.channelsAlerts,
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
          child: _Badge(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Badge.count(count: server.mentions, maxCount: 99),
            ),
          ),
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
        PositionedDirectional(
          key: const ValueKey('link'),
          top: -5,
          end: -5,
          child: mark,
        ),
    ];
  }

  /// An alert already says that something is wrong.
  Widget? _linkMark(ObbyColors colors) => server.hasAlert
      ? null
      : server.isOff
      ? _Badge(
          child: Icon(
            Icons.power_settings_new_rounded,
            size: 16,
            color: colors.muted,
          ),
        )
      : switch (server.phase) {
          ConnectionPhase.registered => null,
          ConnectionPhase.negotiating ||
          ConnectionPhase.registering => AfterWait(
            child: _Badge(
              child: SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: colors.text,
                ),
              ),
            ),
          ),
          ConnectionPhase.disconnected => _Badge(
            child: Icon(
              Icons.sync_problem_rounded,
              size: 16,
              color: colors.text,
            ),
          ),
        };
}

/// Stands for a server without a picture.
class TileLetter extends StatelessWidget {
  const new(this.name, {required this.isSelected, super.key});

  final String name;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Center(
      child: Text(
        name.characters.take(1).toString().toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: Theme.of(context).textTheme.titleLarge!
            .copyWith(color: isSelected ? colors.onAccent : colors.text),
      ),
    );
  }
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
    final isAway = server.isOff || server.phase == ConnectionPhase.disconnected;
    final letter = TileLetter(server.name, isSelected: isSelected);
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
