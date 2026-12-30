import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/servers/public_servers.dart';
import 'package:obby_mobile/features/servers/server_tile.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';

/// Shows the public servers, to pick one from.
class Discover extends StatefulWidget {
  const new({
    required this.list,
    required this.pictureBuilder,
    required this.onOpen,
    this.strips = const [],
    super.key,
  });

  final PublicServers list;

  /// Builds the picture at an address, or [Widget] while there is none.
  final Widget Function(String address, Widget fallback) pictureBuilder;
  final ValueChanged<PublicServer> onOpen;
  final List<Widget> strips;

  @override
  State<Discover> createState() => _DiscoverState();
}

class _DiscoverState extends State<Discover> {
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.list.servers == null) unawaited(widget.list.load());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverList.list(
          children: [
            const SizedBox(height: 16),
            ...widget.strips,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.homeDiscover, style: text.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    l10n.serversListFrom(widget.list.base.host),
                    style: text.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _query,
                    autocorrect: false,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.serversSearch,
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        ),
        ListenableBuilder(
          listenable: Listenable.merge([widget.list, _query]),
          builder: _results,
        ),
        const SliverSafeArea(
          top: false,
          sliver: SliverToBoxAdapter(child: SizedBox(height: 16)),
        ),
      ],
    );
  }

  Widget _results(BuildContext context, _) {
    final l10n = L10n.of(context);
    final servers = widget.list.servers;
    if (servers == null) {
      return SliverToBoxAdapter(
        child: widget.list.hasFailed
            ? ActionStrip(
                l10n.serversListFailed,
                action: l10n.startTryAgain,
                onAction: widget.list.load,
              )
            : const AfterWait(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
      );
    }
    final wanted = _query.text.trim().toLowerCase();
    final found = [
      for (final server in servers)
        if ('${server.name}\n${server.description}'.toLowerCase().contains(
          wanted,
        ))
          server,
    ];
    if (found.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l10n.serversNoneFound),
        ),
      );
    }
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 440,
        mainAxisExtent: _ServerRow.heightIn(context),
      ),
      itemCount: found.length,
      itemBuilder: (context, index) => _ServerRow(
        found[index],
        pictureBuilder: widget.pictureBuilder,
        onTap: () => widget.onOpen(found[index]),
      ),
    );
  }
}

class _ServerRow extends StatelessWidget {
  const new(this.server, {required this.pictureBuilder, required this.onTap});

  /// Room for the name, the description and the counts.
  static double heightIn(BuildContext context) {
    final TextTheme(:titleMedium, :bodySmall, :labelSmall) = Theme.of(context)
        .textTheme;
    final lines = [
      for (final style in [titleMedium!, bodySmall!, labelSmall!])
        style.fontSize! * style.height!,
    ].sum;
    return MediaQuery.textScalerOf(context).scale(lines) + 20;
  }

  final PublicServer server;
  final Widget Function(String address, Widget fallback) pictureBuilder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final letter = TileLetter(server.name, isSelected: false);
    final counts = [
      if (server.users case final users?) l10n.serversUsers(users),
      if (server.channels case final channels?) l10n.serversChannels(channels),
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          spacing: 12,
          children: [
            StoneTile(
              isSelected: false,
              child: switch (server.icon) {
                final icon? => pictureBuilder(icon, letter),
                null => letter,
              },
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (line, style) in [
                    (server.name, text.titleMedium!),
                    (server.description, text.bodySmall!),
                    (counts, text.labelSmall!),
                  ])
                    if (line.isNotEmpty)
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
