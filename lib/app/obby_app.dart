import 'dart:async';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/router.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/app_shell.dart';
import 'package:obby_mobile/app/shell/channel_members.dart';
import 'package:obby_mobile/app/shell/channel_settings.dart';
import 'package:obby_mobile/app/shell/chat_search.dart';
import 'package:obby_mobile/app/shell/list_pane.dart';
import 'package:obby_mobile/app/shell/open_chat.dart';
import 'package:obby_mobile/app/shell/open_person.dart';
import 'package:obby_mobile/app/shell/own_profile.dart';
import 'package:obby_mobile/app/shell/server_link.dart';
import 'package:obby_mobile/app/shell/shared_in.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart' show foldName;
import 'package:obby_mobile/features/calls/call_bar.dart';
import 'package:obby_mobile/features/calls/call_page.dart';
import 'package:obby_mobile/features/calls/small_call.dart';
import 'package:obby_mobile/features/media/player/small_window.dart';
import 'package:obby_mobile/features/media/player/system_controls.dart';
import 'package:obby_mobile/features/settings/settings_page.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

class ObbyApp extends StatefulWidget {
  const new(
    this.folders, {
    this.networkChanges = const Stream.empty(),
    this.links = const Stream.empty(),
    this.shared = const Stream.empty(),
    this.gateNetwork = const GateNetwork(),
    super.key,
  });

  final AppFolders folders;
  final Stream<void> networkChanges;

  /// The links that other apps open with ours.
  final Stream<String> links;

  /// What other apps share with us.
  final Stream<Shared> shared;
  final GateNetwork gateNetwork;

  @override
  State<ObbyApp> createState() => ObbyAppState();
}

class ObbyAppState extends State<ObbyApp> with SingleTickerProviderStateMixin {
  /// Null while the system refuses to read the settings.
  Startup? get startup => _startup;
  Startup? _startup;

  late final ShellState _shell = ShellState(
    vsync: this,
    hasMembers: (server, chat) =>
        savedTarget(_startup!.values, server, chat).isChannel,
  );
  final _insideFrame = GlobalKey<NavigatorState>();
  late final GoRouter _router = obbyRouter(
    shell: AppShell(
      state: _shell,
      list: ListPane(_shell, key: GlobalKey()),
      chat: OpenChat(_shell),
      side: (side) => switch (side) {
        SidePane.search => ChatSearch(_shell),
        SidePane.members => ChannelMembers(_shell),
        SidePane.profile => PersonPane(_shell),
      },
    ),
    insideFrame: _insideFrame,
    frame: (child) => Consumer<Startup>(
      builder: (_, startup, _) => CallFrame(
        startup.calls,
        onOpen: () {
          // Two taps can come before the page is there.
          if (_router.state.path != '/call') unawaited(_router.push('/call'));
        },
        child: child,
      ),
    ),
    aboveFrame: [
      GoRoute(
        path: '/call',
        builder: (_, _) => Consumer<Startup>(
          builder: (_, startup, _) => CallPage(
            startup.calls,
            picturesOf: (server) =>
                (_, metadata, fallback) => GatedPicture(
                  server: server,
                  address: metadata['avatar'],
                  fallback: fallback,
                ),
          ),
        ),
      ),
    ],
    screens: [
      GoRoute(
        path: 'settings',
        builder: (_, _) => Consumer<Startup>(
          builder: (_, startup, _) => SettingsPage(startup.connections),
        ),
      ),
      GoRoute(
        path: 'profile/:server',
        builder: (_, state) => OwnProfile(state.pathParameters['server']!),
      ),
      GoRoute(
        path: 'channel/:server/:channel',
        builder: (_, state) => ChannelSettings(
          state.pathParameters['server']!,
          state.pathParameters['channel']!,
        ),
      ),
    ],
  );

  late final StreamSubscription<String> _links;
  ServerLink? _link;
  late final StreamSubscription<Shared> _shares;
  Shared? _shared;

  @override
  void initState() {
    super.initState();
    _start();
    _links = widget.links.listen((text) {
      if (ChatLink.parse(text) case final ServerLink link) {
        _link = link;
        _openWaiting();
      }
    });
    _shares = widget.shared.listen((shared) {
      if (_shared case final replaced?) unawaited(deleteShared(replaced));
      _shared = shared;
      _openWaiting();
    });
  }

  /// What another app hands us can start the app, and then it waits for the
  /// servers.
  void _openWaiting() {
    final context = _insideFrame.currentContext;
    if (context == null || _startup?.connections == null) return;
    if (_link case final link?) {
      _link = null;
      openServerLink(context, _shell, link);
    }
    if (_shared case final shared?) {
      _shared = null;
      unawaited(takeShared(context, _shell, shared));
    }
  }

  @override
  void dispose() {
    unawaited(_links.cancel());
    unawaited(_shares.cancel());
    unawaited(_startup?.close());
    _router.dispose();
    _shell.dispose();
    super.dispose();
  }

  void _start() {
    try {
      _startup = Startup(
        widget.folders,
        networkChanges: widget.networkChanges,
        gateNetwork: widget.gateNetwork,
      );
    } on FileSystemException {
      return;
    }
    _restoreShell();
    _shell.addListener(_rememberShell);
    _startup!.addListener(_openWaiting);
    unawaited(_startup!.run());
  }

  void _restoreShell() {
    final values = _startup!.values;
    _shell.listWidth = values
        .of(Setting.listWidth)
        .value
        .clamp(PaneLayout.minListWidth, PaneLayout.maxListWidth);
    final server = values.of(Setting.openServer).value;
    if (!values.of(Setting.servers).value.contains(server)) return;
    final chat = values.of(Setting.openChat, server: server).value;
    if (chat.isEmpty) {
      _shell.openServer(server);
    } else {
      _shell.openChat(server: server, chat: chat);
    }
  }

  void _rememberShell() {
    final values = _startup!.values;
    final ShellState(:server, :chat, :listWidth) = _shell;
    values.of(Setting.listWidth).value = listWidth;
    values.of(Setting.openServer).value = server ?? '';
    if (server == null) return;
    values.of(Setting.openChat, server: server).value = chat ?? '';
    if (chat == null) return;
    final id = foldName(values, server, chat);
    final closedAt = values.of(Setting.closedAtMs, server: server, chat: id);
    if (closedAt.value == 0) return;
    closedAt.value = 0;
    unawaited(_startup!.connections?[server]?.reopenChat(chat));
  }

  @override
  Widget build(BuildContext context) {
    final startup = _startup;
    Widget app(ThemeMode mode) => MaterialApp.router(
      title: 'Obby',
      debugShowCheckedModeBanner: false,
      theme: obbyTheme(Brightness.light),
      darkTheme: obbyTheme(Brightness.dark),
      themeMode: mode,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      localeListResolutionCallback: resolveLocale,
      routerConfig: _router,
      builder: (context, shell) => AnnotatedRegion(
        value: Theme.of(context).appBarTheme.systemOverlayStyle!,
        child: startup == null
            ? _Unreadable(() => setState(_start))
            : SmallWindow(
                startup.player,
                call: startup.calls.spotlight,
                callBuilder: SmallCall.new,
                child: SystemControls(startup.player, child: shell!),
              ),
      ),
    );
    return startup == null
        ? app(.system)
        : MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: startup),
              Provider.value(value: startup.values),
              Provider.value(value: startup.drafts),
              Provider.value(value: startup.calls),
            ],
            child: ValueListenableBuilder(
              valueListenable: startup.values.of(Setting.theme),
              builder: (_, mode, _) => app(mode),
            ),
          );
  }
}

/// Flutter only compares the region, and Hong Kong or a phone set to
/// traditional characters elsewhere would get the simplified ones.
@visibleForTesting
Locale resolveLocale(List<Locale>? wanted, Iterable<Locale> known) =>
    basicLocaleListResolution([
      for (final locale in wanted ?? const <Locale>[])
        switch (locale) {
          Locale(languageCode: 'zh', scriptCode: 'Hant') ||
          Locale(
            languageCode: 'zh',
            scriptCode: null,
            countryCode: 'HK' || 'MO',
          ) => const Locale('zh', 'TW'),
          _ => locale,
        },
    ], known);

class _Unreadable extends StatelessWidget {
  const new(this.onTryAgain);

  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: ActionStrip(
            l10n.startUnreadable,
            action: l10n.startTryAgain,
            onAction: onTryAgain,
          ),
        ),
      ),
    );
  }
}
