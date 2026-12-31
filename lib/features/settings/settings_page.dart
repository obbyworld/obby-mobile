import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/features/settings/setting_group.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/features/settings/setting_rows.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// The groups of settings with a search. A narrow window shows the open group
/// on top of them, and any other beside them.
class SettingsPage extends StatefulWidget {
  const new(this.connections, {super.key});

  /// Null until the app has started.
  final Connections? connections;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _navigator = GlobalKey<NavigatorState>();
  final _query = TextEditingController();
  final GlobalKey _listKey = GlobalKey();
  final Map<SettingGroup, GlobalKey> _pageKeys = {
    for (final group in SettingGroup.values) group: GlobalKey(),
  };
  final _typed = <Setting<Object>, TextEditingController>{};
  bool _hasTyped = false;
  SettingGroup? _open;

  static const _listWidth = 320.0;

  @override
  void dispose() {
    _query.dispose();
    for (final text in _typed.values) {
      text.dispose();
    }
    super.dispose();
  }

  TextEditingController _typedIn(Setting<Object> setting) => _typed.putIfAbsent(
    setting,
    () => TextEditingController()..addListener(_onTyped),
  );

  void _onTyped() {
    final hasTyped = _typed.values.any((text) => text.text.trim().isNotEmpty);
    if (hasTyped != _hasTyped) setState(() => _hasTyped = hasTyped);
  }

  Future<void> _askToLeave(NavigatorState navigator) async {
    if (!await askToDiscard(context) || !mounted) return;
    for (final text in _typed.values) {
      text.clear();
    }
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final scale = textScaleOf(media);
    final rows = settingRows(
      L10n.of(context),
      widget.connections,
      typedIn: _typedIn,
    );
    final isWide = media.size.width / scale >= 2 * _listWidth;
    final open = _open ?? (isWide ? SettingGroup.values.first : null);
    final list = _GroupList(
      key: _listKey,
      rows: rows,
      query: _query,
      open: isWide ? open : null,
      onOpen: (group) => setState(() => _open = group),
      onBack: Navigator.of(context).maybePop,
    );
    final page = open == null
        ? null
        : _GroupPage(
            open,
            [
              for (final row in rows)
                if (row.group == open) row,
            ],
            key: _pageKeys[open],
            hasBack: !isWide,
          );
    final asks = _hasTyped && (isWide || page == null);
    return PopScope(
      canPop: !asks,
      onPopInvokedWithResult: (hasLeft, _) {
        if (!hasLeft && asks) unawaited(_askToLeave(Navigator.of(context)));
      },
      child: isWide ? _besides(list, page!) : _onTop(list, page),
    );
  }

  Widget _besides(Widget list, Widget page) {
    final isLtr = Directionality.of(context) == TextDirection.ltr;
    return Row(
      children: [
        SizedBox(
          width: _listWidth * textScaleOf(MediaQuery.of(context)),
          child: MediaQuery.removePadding(
            context: context,
            removeRight: isLtr,
            removeLeft: !isLtr,
            child: list,
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeLeft: isLtr,
            removeRight: !isLtr,
            child: page,
          ),
        ),
      ],
    );
  }

  Widget _onTop(Widget list, Widget? page) => NavigatorPopHandler(
    enabled: page != null,
    onPopWithResult: (_) => _navigator.currentState!.maybePop(),
    child: Navigator(
      key: _navigator,
      pages: [
        MaterialPage<void>(child: list),
        if (page != null)
          MaterialPage<void>(
            key: ValueKey(_open),
            canPop: !_hasTyped,
            onPopInvoked: (hasLeft, _) {
              if (!hasLeft) unawaited(_askToLeave(_navigator.currentState!));
            },
            child: page,
          ),
      ],
      onDidRemovePage: (removed) {
        if (removed.key == ValueKey(_open)) setState(() => _open = null);
      },
    ),
  );
}

class _GroupList extends StatelessWidget {
  const new({
    required this.rows,
    required this.query,
    required this.open,
    required this.onOpen,
    required this.onBack,
    super.key,
  });

  final List<SettingRow> rows;
  final TextEditingController query;
  final SettingGroup? open;
  final ValueChanged<SettingGroup> onOpen;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    return Scaffold(
      backgroundColor: colors.pane,
      appBar: AppBar(
        backgroundColor: colors.pane,
        leading: BackButton(onPressed: onBack),
        title: Text(l10n.settingsTitle),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListenableBuilder(
          listenable: query,
          builder: (context, _) => ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: query,
                  autocorrect: false,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: l10n.settingsSearch,
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: query.text.isEmpty
                        ? null
                        : CloseButton(onPressed: query.clear),
                  ),
                ),
              ),
              if (query.text.trim().isEmpty)
                for (final group in SettingGroup.values)
                  _groupTile(context, group)
              else
                ..._found(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _groupTile(BuildContext context, SettingGroup group) => ListTile(
    leading: Icon(group.icon),
    title: Text(group.titleIn(L10n.of(context))),
    subtitle: Text(
      [
        for (final row in rows)
          if (row.group == group) row.title,
      ].join(', '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    selected: group == open,
    onTap: () => onOpen(group),
  );

  List<Widget> _found(BuildContext context) {
    final l10n = L10n.of(context);
    final wanted = query.text.toLowerCase().split(RegExp(r'\s+'));
    final found = rows
        .where((row) {
          final text = '${row.searchText} ${row.group.titleIn(l10n)}'
              .toLowerCase();
          return wanted.every(text.contains);
        })
        .groupListsBy((row) => row.group);
    return [
      if (found.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l10n.settingsNoneFound),
        ),
      for (final MapEntry(key: group, value: rows) in found.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              group.titleIn(l10n),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        ),
        for (final row in rows)
          KeyedSubtree(key: ValueKey(row.title), child: row),
      ],
    ];
  }
}

class _GroupPage extends StatelessWidget {
  const new(this.group, this.rows, {required this.hasBack, super.key});

  final SettingGroup group;
  final List<SettingRow> rows;
  final bool hasBack;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: hasBack,
      title: Text(group.titleIn(L10n.of(context))),
    ),
    body: SafeArea(
      top: false,
      bottom: false,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(children: rows),
          ),
        ),
      ),
    ),
  );
}
