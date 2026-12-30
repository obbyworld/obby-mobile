import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/servers/server_rail_model.dart';
import 'package:obby_mobile/features/servers/server_tile.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_list.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const railBreadth = 72.0;
const _home = 'rail:home';
const _add = 'rail:add';
const _bouncerPadding = 6.0;

/// The servers the reader is on, in their own order, between Home and Add.
class ServerRail extends StatefulWidget {
  const new({
    required this.entries,
    required this.order,
    required this.selectedId,
    required this.pictureBuilder,
    required this.onHome,
    required this.onSelect,
    required this.onAdd,
    required this.onReconnect,
    required this.onOrderChanged,
    this.actionsFor,
    this.axis = Axis.vertical,
    super.key,
  });

  final List<RailEntry> entries;
  final OrderTree order;

  /// Null while Home is open.
  final String? selectedId;
  final ServerPictureBuilder pictureBuilder;
  final VoidCallback onHome;
  final ValueChanged<String> onSelect;
  final VoidCallback onAdd;
  final ValueChanged<String> onReconnect;
  final ValueChanged<OrderTree> onOrderChanged;

  /// The actions of a server, shown above the ones that move it.
  final List<RowAction> Function(String id)? actionsFor;
  final Axis axis;

  @override
  State<ServerRail> createState() => _ServerRailState();
}

class _ServerRailState extends State<ServerRail> {
  final _list = GlobalKey<ReorderListState>();

  OrderTree get _order =>
      widget.order.including(widget.entries.map((entry) => entry.id));

  void _showActions(RailEntry entry, ServerEntry server) {
    unawaited(
      showRowSheet(
        context,
        title: server.name,
        actions: [
          if (!server.isOff && server.phase == ConnectionPhase.disconnected)
            RowAction(
              label: L10n.of(context).serversReconnect,
              icon: Icons.sync_rounded,
              onPressed: () => widget.onReconnect(server.id),
            ),
          ...?widget.actionsFor?.call(server.id),
          ...moveActions(context, _list.currentState!, entry.id),
        ],
      ),
    );
  }

  /// A bouncer moves as one row, so we find the network under the finger.
  ServerEntry _serverAt(RailEntry entry, Offset finger) => switch (entry) {
    ServerEntry() => entry,
    BouncerEntry() => () {
      final row = _list.currentState!.rectOf(entry.id);
      final along = widget.axis == Axis.vertical
          ? finger.dy - row.top
          : Directionality.of(context) == TextDirection.ltr
          ? finger.dx - row.left
          : row.right - finger.dx;
      final servers = _serversOf(entry);
      final index = (along - _bouncerPadding) ~/ railStep;
      return servers[index.clamp(0, servers.length - 1)];
    }(),
  };

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final entries = {for (final entry in widget.entries) entry.id: entry};
    final isVertical = widget.axis == Axis.vertical;
    return Material(
      color: colors.rail,
      child: SafeArea(
        right: !isVertical,
        bottom: isVertical,
        top: isVertical,
        child: SizedBox(
          width: isVertical ? railBreadth : null,
          height: isVertical ? null : railBreadth,
          child: ReorderList(
            key: _list,
            axis: widget.axis,
            showScrollbar: false,
            background: colors.rail,
            padding: isVertical
                ? const EdgeInsets.symmetric(vertical: 8)
                : const EdgeInsets.symmetric(horizontal: 8),
            rows: [
              const ReorderRow.fixed(_home, extent: railStep),
              for (final node in _order.nodes)
                if (entries[node.id] case final entry?)
                  ReorderRow.item(
                    entry.id,
                    extent: switch (entry) {
                      ServerEntry() => railStep,
                      BouncerEntry() =>
                        _serversOf(entry).length * railStep +
                            2 * _bouncerPadding,
                    },
                    scope: 'servers',
                  ),
              const ReorderRow.fixed(_add, extent: railStep),
            ],
            onMove: (move) =>
                widget.onOrderChanged(_order.place(move.id, move.to)),
            onActions: (id, finger) {
              final entry = entries[id]!;
              _showActions(entry, _serverAt(entry, finger));
            },
            builder: (context, id, phase) => switch (entries[id]) {
              final ServerEntry server => _tile(server),
              final BouncerEntry bouncer => _BouncerGroup(
                name: bouncer.name,
                accent: bouncer.accent,
                axis: widget.axis,
                children: [
                  for (final server in _serversOf(bouncer))
                    Semantics(
                      container: true,
                      child: SizedBox.square(
                        dimension: railStep,
                        child: _tile(server),
                      ),
                    ),
                ],
              ),
              null => _RailButton(
                isHome: id == _home,
                isSelected: id == _home && widget.selectedId == null,
                onTap: id == _home ? widget.onHome : widget.onAdd,
              ),
            },
          ),
        ),
      ),
    );
  }

  Widget _tile(ServerEntry server) => ServerTile(
    server: server,
    isSelected: server.id == widget.selectedId,
    pictureBuilder: widget.pictureBuilder,
    onTap: () => widget.onSelect(server.id),
  );
}

List<ServerEntry> _serversOf(BouncerEntry entry) => [
  ...entry.networks,
  entry.control,
];

class _RailButton extends StatelessWidget {
  const new({
    required this.isHome,
    required this.isSelected,
    required this.onTap,
  });

  final bool isHome;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    return Tooltip(
      message: isHome ? l10n.serversHome : l10n.serversAdd,
      child: Center(
        child: Semantics(
          button: true,
          selected: isHome ? isSelected : null,
          child: StoneTile(
            isSelected: isSelected,
            color: colors.pane,
            onTap: onTap,
            child: Icon(
              isHome ? Icons.home_rounded : Icons.add_rounded,
              color: isSelected ? colors.onAccent : colors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// The surface that ties the networks of a bouncer together.
class _BouncerGroup extends StatelessWidget {
  const new({
    required this.name,
    required this.accent,
    required this.axis,
    required this.children,
  });

  final String name;
  final Color? accent;
  final Axis axis;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final accent = this.accent;
    return Semantics(
      label: name,
      explicitChildNodes: true,
      child: Center(
        child: Container(
          padding: axis == Axis.vertical
              ? const EdgeInsets.symmetric(vertical: _bouncerPadding - 2)
              : const EdgeInsets.symmetric(horizontal: _bouncerPadding - 2),
          decoration: BoxDecoration(
            color: accent == null
                ? colors.pane
                : Color.alphaBlend(accent.withValues(alpha: 0.18), colors.rail),
            borderRadius: BorderRadius.circular(ObbyRadius.panel + 4),
          ),
          child: Flex(
            direction: axis,
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      ),
    );
  }
}
