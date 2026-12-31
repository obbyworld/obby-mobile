import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/router.dart';
import 'package:obby_mobile/app/shell/app_shell.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Tries the panes, the sheets and the routes with made up content:
/// `flutter run -t tool/demo/panes.dart`
void main() => runApp(const PanesDemo());

class PanesDemo extends StatefulWidget {
  const new({super.key});

  @override
  State<PanesDemo> createState() => PanesDemoState();
}

class PanesDemoState extends State<PanesDemo>
    with SingleTickerProviderStateMixin {
  late final ShellState shell =
      ShellState(vsync: this, hasMembers: (_, _) => false)
        ..openChat(server: 'Libera', chat: '#general', side: SidePane.members)
        ..panes.show(Pane.list);
  late final GoRouter router = obbyRouter(
    frame: (child) => child,
    shell: AppShell(
      state: shell,
      list: _DemoList(shell),
      chat: _DemoChat(shell),
      side: _DemoSide.new,
    ),
    screens: [
      GoRoute(
        path: 'servers/:server/settings',
        builder: (context, state) =>
            _DemoScreen('${state.pathParameters['server']} settings'),
      ),
      GoRoute(
        path: 'media',
        builder: (context, state) => const _DemoScreen('Media'),
      ),
    ],
  );

  @override
  void dispose() {
    router.dispose();
    shell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    debugShowCheckedModeBanner: false,
    theme: obbyTheme(Brightness.light),
    darkTheme: obbyTheme(Brightness.dark),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    routerConfig: router,
  );
}

const _servers = ['Libera', 'Example', 'OFTC'];

class _DemoList extends StatelessWidget {
  const new(this.shell);

  final ShellState shell;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Row(
      children: [
        ColoredBox(
          color: colors.rail,
          child: SafeArea(
            right: false,
            child: SizedBox(
              width: 72,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  for (final server in _servers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: IconButton.filledTonal(
                        tooltip: server,
                        onPressed: () => shell.openServer(server),
                        icon: Text(server[0].toUpperCase()),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: SafeArea(
            left: false,
            child: Column(
              children: [
                Expanded(child: _channels(context)),
                _userPanel(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _channels(BuildContext context) => ListenableBuilder(
    listenable: shell,
    builder: (context, _) => ListView.builder(
      itemCount: 60,
      itemBuilder: (context, index) {
        final name = index == 0 ? '#general' : '#channel-$index';
        return ListTile(
          selected: name == shell.chat,
          selectedTileColor: ObbyColors.of(context).raised,
          leading: const Icon(Icons.tag),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => shell.openChat(
            server: shell.server!,
            chat: name,
            side: SidePane.members,
          ),
          onLongPress: () =>
              showObbySheet<void>(context, title: name, child: _Actions(name)),
        );
      },
    ),
  );

  Widget _userPanel(BuildContext context) => ColoredBox(
    color: ObbyColors.of(context).raised,
    child: Row(
      children: [
        const SizedBox(width: 12),
        const Expanded(
          child: Text('someone', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        IconButton(
          tooltip: 'Search',
          onPressed: () => shell.openSide(SidePane.search),
          icon: const Icon(Icons.search),
        ),
        IconButton(
          tooltip: 'Mentions',
          onPressed: () {},
          icon: const Icon(Icons.alternate_email),
        ),
        IconButton(
          tooltip: 'Settings',
          onPressed: () => context.push('/servers/${shell.server}/settings'),
          icon: const Icon(Icons.settings),
        ),
      ],
    ),
  );
}

class _Actions extends StatelessWidget {
  const new(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final label in ['Mark as read', 'Invite user', 'Copy channel name'])
        ListTile(title: Text(label), onTap: () => Navigator.pop(context)),
      ListTile(
        title: const Text('Leave channel'),
        textColor: ObbyColors.of(context).danger,
        onTap: () async {
          final leaves = await confirmDestructive(
            context,
            title: 'Leave $name?',
            action: 'Leave channel',
          );
          if (leaves && context.mounted) Navigator.pop(context);
        },
      ),
      const Padding(
        padding: EdgeInsets.all(16),
        child: TextField(decoration: InputDecoration(hintText: 'Set a topic…')),
      ),
    ],
  );
}

class _DemoChat extends StatelessWidget {
  const new(this.shell);

  final ShellState shell;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        _header(context),
        Expanded(
          child: ListView.builder(
            reverse: true,
            itemCount: 400,
            itemBuilder: (context, index) => _DemoMessage(index),
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(12),
          child: TextField(decoration: InputDecoration(hintText: 'Message')),
        ),
      ],
    ),
  );

  Widget _header(BuildContext context) {
    final panes = PaneScope.of(context);
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          if (panes.listDocked)
            const SizedBox(width: 16)
          else
            BackButton(onPressed: panes.controller.back),
          Expanded(
            child: ListenableBuilder(
              listenable: shell,
              builder: (context, _) => Text(
                shell.chat ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          const _FrameTimes(),
          IconButton(
            tooltip: 'Media',
            onPressed: () => context.push('/media'),
            icon: const Icon(Icons.photo_outlined),
          ),
          if (!panes.sideDocked)
            IconButton(
              tooltip: 'Members',
              onPressed: () => shell.openSide(SidePane.members),
              icon: const Icon(Icons.people_outline),
            ),
        ],
      ),
    );
  }
}

/// The slowest of the last 120 frames, to read on a device in a profile build.
class _FrameTimes extends StatefulWidget {
  const new();

  @override
  State<_FrameTimes> createState() => _FrameTimesState();
}

class _FrameTimesState extends State<_FrameTimes> {
  final ValueNotifier<int> _worst = ValueNotifier(0);
  final _recent = <int>[];

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_record);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_record);
    _worst.dispose();
    super.dispose();
  }

  void _record(List<FrameTiming> timings) {
    _recent.addAll([
      for (final timing in timings)
        timing.buildDuration.inMicroseconds +
            timing.rasterDuration.inMicroseconds,
    ]);
    if (_recent.length > 120) _recent.removeRange(0, _recent.length - 120);
    _worst.value = _recent.reduce((a, b) => a > b ? a : b);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _worst,
    builder: (context, _) => Text(
      '${(_worst.value / 1000).toStringAsFixed(1)} ms',
      style: Theme.of(context).textTheme.labelSmall,
    ),
  );
}

class _DemoMessage extends StatelessWidget {
  const new(this.index);

  final int index;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: colors.raised,
            child: Text('${index % 10}'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'someone-$index',
                  style: Theme.of(context).textTheme.titleMedium?.mono,
                ),
                Text('A message with some text in it. ' * (index % 4 + 1)),
                if (index % 7 == 2)
                  SidewaysGesture(
                    child: SingleChildScrollView(
                      key: ValueKey('code-$index'),
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        'final answer = list.where((item) => item.isOpen);' * 3,
                        style: Theme.of(context).textTheme.bodyMedium?.mono,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoSide extends StatelessWidget {
  const new(this.pane);

  final SidePane pane;

  @override
  Widget build(BuildContext context) {
    final panes = PaneScope.of(context);
    return SafeArea(
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: Row(
              children: [
                if (panes.sideDocked)
                  const SizedBox(width: 16)
                else
                  BackButton(onPressed: panes.controller.back),
                Expanded(
                  child: Text(
                    pane.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Search',
                  onPressed: () => showObbyListSheet<void>(
                    context,
                    title: 'Members',
                    builder: (context, scroll) => ListView.builder(
                      controller: scroll,
                      itemCount: 80,
                      itemBuilder: (context, index) =>
                          ListTile(title: Text('someone-$index')),
                    ),
                  ),
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: 200,
              itemBuilder: (context, index) => ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text('someone-$index', maxLines: 1),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoScreen extends StatelessWidget {
  const new(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListView.builder(
      itemCount: 40,
      itemBuilder: (context, index) => ListTile(title: Text('Row $index')),
    ),
  );
}
