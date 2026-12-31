import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/servers/server_tile.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The networks of a bouncer, to open or change one.
class NetworkList extends StatelessWidget {
  new({
    required Iterable<BouncerNetwork> networks,
    required this.isConnected,
    required this.onOpen,
    required this.onEdit,
    required this.onAdd,
    super.key,
  }) : _networks = networks.sortedByCompare(
         (network) => (
           _states.indexOf(network.attributes['state'] ?? ''),
           nameOfNetwork(network).toLowerCase(),
         ),
         (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : b.$1 - a.$1,
       );

  /// As the bouncer calls them, the last one first in the list.
  static const _states = ['disconnected', 'connecting', 'connected'];

  final List<BouncerNetwork> _networks;

  /// Only the bouncer itself can change its networks.
  final bool isConnected;

  final ValueChanged<BouncerNetwork> onOpen;
  final ValueChanged<BouncerNetwork> onEdit;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final intro = Text(
      _networks.isEmpty ? l10n.bouncerNone : l10n.bouncerPick,
      style: Theme.of(context).textTheme.bodyMedium,
    );
    return ListView.builder(
      padding:
          MediaQuery.paddingOf(context).copyWith(top: 0) +
          const EdgeInsets.only(bottom: 16),
      itemCount: _networks.length + 1,
      itemBuilder: (context, index) => index == 0
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  if (_networks.isNotEmpty)
                    intro
                  else if (isConnected)
                    // The bouncer sends them one by one and never says that
                    // it is done.
                    AfterWait(child: intro),
                  if (isConnected)
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.add_rounded),
                      label: Text(l10n.bouncerAdd),
                      onPressed: onAdd,
                    ),
                ],
              ),
            )
          : _row(_networks[index - 1]),
    );
  }

  Widget _row(BouncerNetwork network) => _NetworkRow(
    network,
    onOpen: () => onOpen(network),
    onEdit: isConnected ? () => onEdit(network) : null,
  );
}

String nameOfNetwork(BouncerNetwork network) =>
    network.attributes['name'] ?? network.attributes['host'] ?? network.id;

class _NetworkRow extends StatelessWidget {
  const new(this.network, {required this.onOpen, required this.onEdit});

  final BouncerNetwork network;
  final VoidCallback onOpen;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final attributes = network.attributes;
    final name = shownName(nameOfNetwork(network));
    final state = switch (attributes['state']) {
      'connected' => l10n.bouncerConnected,
      'connecting' => l10n.channelsConnecting,
      _ => l10n.channelsNotConnected,
    };
    final address = [
      ?attributes['host'],
      ?attributes['port'],
    ].map(shownName).join(':');
    return Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  spacing: 12,
                  children: [
                    StoneTile(
                      isSelected: false,
                      child: TileLetter(name, isSelected: false),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          OneLine(name, style: text.titleMedium),
                          OneLine(
                            [
                              state,
                              if (attributes['nickname'] case final nick?)
                                shownName(nick),
                            ].join(' · '),
                            style: text.bodySmall,
                          ),
                          if (address.isNotEmpty && address != name)
                            OneLine(address, style: text.bodySmall!.mono),
                          if (attributes['error'] case final error?)
                            Text(
                              shownName(error),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall!.copyWith(
                                color: colors.danger,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (onEdit != null)
          IconButton(
            tooltip: l10n.bouncerEdit(name),
            icon: const Icon(Icons.edit_outlined),
            onPressed: onEdit,
          ),
      ],
    );
  }
}
