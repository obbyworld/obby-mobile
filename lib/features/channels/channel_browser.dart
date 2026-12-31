import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/channels/channel_directory.dart';
import 'package:obby_mobile/features/channels/channel_filters.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The channels of a server, to join one.
class ChannelBrowser extends StatefulWidget {
  const new({
    required this.directory,
    required this.state,
    required this.isJoined,
    required this.onOpen,
    required this.failureText,
    this.header,
    super.key,
  });

  final ChannelDirectory directory;
  final ClientState state;
  final bool Function(String channel) isJoined;

  /// Opens a channel, and joins one that [isJoined] does not know.
  final ValueChanged<String> onOpen;

  /// Says why there is no list.
  final String Function(SendFailure failure, L10n l10n) failureText;

  /// Scrolls away with the list.
  final Widget? header;

  @override
  State<ChannelBrowser> createState() => _ChannelBrowserState();
}

class _ChannelBrowserState extends State<ChannelBrowser> {
  final _query = TextEditingController();
  bool _isByName = false;

  ChannelDirectory get _directory => widget.directory;
  bool get _isConnected => widget.state.phase == ConnectionPhase.registered;

  /// Kept, because a keystroke or a scroll may not sort thousands again.
  List<ListedChannel> _found = const [];
  List<ListedChannel>? _source;
  List<(String, ListedChannel)> _sorted = const [];

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(_search));
    _directory.addListener(_onList);
    _sort();
  }

  /// A hidden pane has no ticker, and a list nobody looks at costs data.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadOnce();
  }

  @override
  void didUpdateWidget(ChannelBrowser old) {
    super.didUpdateWidget(old);
    if (old.directory != _directory) {
      old.directory.removeListener(_onList);
      _directory.addListener(_onList);
    }
    if (_source != _directory.channels) _sort();
    _loadOnce();
  }

  @override
  void dispose() {
    _directory.removeListener(_onList);
    _query.dispose();
    super.dispose();
  }

  void _loadOnce() {
    if (!TickerMode.valuesOf(context).enabled || !_isConnected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _directory.channels == null &&
          !_directory.isLoading &&
          _directory.failure == null) {
        _directory.load();
      }
    });
  }

  void _onList() => setState(() {
    if (_source != _directory.channels) _sort();
  });

  void _sort() {
    _source = _directory.channels;
    final channels = [
      for (final channel in _source ?? const <ListedChannel>[])
        ('${channel.name}\n${channel.topic ?? ''}'.toLowerCase(), channel),
    ];
    _sorted = _isByName ? channels.sortedBy((channel) => channel.$1) : channels;
    _search();
  }

  void _search() {
    final wanted = _query.text.trim().toLowerCase();
    _found = [
      for (final (words, channel) in _sorted)
        if (words.contains(wanted)) channel,
    ];
  }

  void _chooseSort() {
    final l10n = L10n.of(context);
    unawaited(
      showRowSheet(
        context,
        title: l10n.browseSort,
        actions: [
          for (final (label, icon, isByName) in [
            (l10n.browseSortUsers, Icons.people_outline_rounded, false),
            (l10n.browseSortName, Icons.sort_by_alpha_rounded, true),
          ])
            RowAction(
              label: label,
              icon: icon,
              isChecked: isByName == _isByName,
              onPressed: () => setState(() {
                _isByName = isByName;
                _sort();
              }),
            ),
        ],
      ),
    );
  }

  void _filter(List<ChannelFilter> offered) => unawaited(
    showObbySheet<void>(
      context,
      title: L10n.of(context).browseFilters,
      child: Builder(
        builder: (context) => ChannelFilterForm(
          offered: offered,
          filters: _directory.filters,
          onApply: (filters) {
            Navigator.pop(context);
            _directory.load(filters: filters);
          },
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => CustomScrollView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    slivers: [
      SliverToBoxAdapter(child: widget.header),
      if (_source != null) SliverToBoxAdapter(child: _tools(context)),
      _results(context),
      const SliverSafeArea(
        top: false,
        sliver: SliverToBoxAdapter(child: SizedBox(height: 16)),
      ),
    ],
  );

  Widget _tools(BuildContext context) {
    final l10n = L10n.of(context);
    final offered = ChannelFilter.offeredBy(widget.state);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12, bottom: 4),
            child: TextField(
              controller: _query,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.browseSearch,
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.serversChannels(_found.length),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              IconButton(
                tooltip: l10n.browseSort,
                icon: const Icon(Icons.swap_vert_rounded),
                onPressed: _chooseSort,
              ),
              if (offered.isNotEmpty && _isConnected)
                IconButton(
                  tooltip: l10n.browseFilters,
                  icon: const Icon(Icons.tune_rounded),
                  isSelected: _directory.filters.isNotEmpty,
                  onPressed: _directory.isLoading
                      ? null
                      : () => _filter(offered),
                ),
              if (_isConnected)
                IconButton(
                  tooltip: l10n.browseRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _directory.isLoading ? null : _directory.load,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _results(BuildContext context) {
    final l10n = L10n.of(context);
    if (_directory.isLoading) {
      return const SliverToBoxAdapter(
        child: AfterWait(
          wait: Duration(milliseconds: 500),
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      );
    }
    if (_directory.failure case final failure?) {
      return SliverToBoxAdapter(
        child: ActionStrip(
          '${l10n.browseFailed}\n'
          '${widget.failureText(failure, l10n)}',
          action: l10n.startTryAgain,
          onAction: _directory.load,
        ),
      );
    }
    if (_found.isEmpty) {
      final note = _source != null
          ? l10n.browseNone
          : widget.state.phase == ConnectionPhase.disconnected
          ? l10n.browseConnect
          : '';
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(note, textAlign: .center),
        ),
      );
    }
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 480,
        mainAxisExtent: _ListedRow.heightIn(context),
      ),
      itemCount: _found.length,
      itemBuilder: (context, index) {
        final channel = _found[index];
        return _ListedRow(
          channel,
          isJoined: widget.isJoined(channel.name),
          onTap: _isConnected ? () => widget.onOpen(channel.name) : null,
        );
      },
    );
  }
}

class _ListedRow extends StatelessWidget {
  const new(this.channel, {required this.isJoined, required this.onTap});

  static double heightIn(BuildContext context) {
    final TextTheme(:titleMedium, :bodySmall) = Theme.of(context).textTheme;
    final lines = [
      for (final style in [titleMedium!, bodySmall!])
        style.fontSize! * style.height!,
    ].sum;
    return MediaQuery.textScalerOf(context).scale(lines) + 20;
  }

  /// The modes that some servers write in front of a topic.
  static final _modes = RegExp(r'^\[\+[^\]]*\]\s*');

  final ListedChannel channel;
  final bool isJoined;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final name = shownName(channel.name);
    final topic = shownText((channel.topic ?? '').replaceFirst(_modes, ''));
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            spacing: 12,
            children: [
              IdentityCircle(
                id: channel.name,
                size: PresenceAvatar.size,
                icon: Icons.tag_rounded,
                isQuiet: true,
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OneLine(name, style: text.titleMedium!.mono),
                    Row(
                      spacing: 4,
                      children: [
                        Icon(
                          Icons.people_outline_rounded,
                          size: 14,
                          color: colors.muted,
                        ),
                        Text(
                          '${channel.users}',
                          semanticsLabel: l10n.serversUsers(channel.users),
                          style: text.bodySmall,
                        ),
                        if (topic.isNotEmpty) ...[
                          Text('·', style: text.bodySmall),
                          Expanded(
                            child: OneLine(topic, style: text.bodySmall),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Text(
                isJoined ? l10n.browseJoined : l10n.channelsJoin,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.5),
                style: text.labelLarge!.copyWith(
                  color: isJoined || onTap == null
                      ? colors.muted
                      : colors.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
