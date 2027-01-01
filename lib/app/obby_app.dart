import 'dart:async';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/chat_notifier.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/phone_language.dart';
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
import 'package:obby_mobile/data/in_order.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/pushes.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/stay_connected.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/engine/session.dart' show Session, foldName;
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
    this.pressedChats = const Stream.empty(),
    this.gateNetwork = const GateNetwork(),
    this.hasWindow = true,
    super.key,
  });

  final AppFolders folders;
  final Stream<void> networkChanges;

  /// The links that other apps open with ours.
  final Stream<String> links;

  /// What other apps share with us.
  final Stream<Shared> shared;

  /// The chats whose notification the reader presses.
  final Stream<NotifiedChat> pressedChats;
  final GateNetwork gateNetwork;

  /// Whether we start in front of the reader, and not for a background run.
  final bool hasWindow;

  @override
  State<ObbyApp> createState() => ObbyAppState();
}

class ObbyAppState extends State<ObbyApp> with SingleTickerProviderStateMixin {
  /// Null while the system refuses to read the settings.
  Startup? get startup => _startup;
  Startup? _startup;
  final _notified = ShownNotifications();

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

  late final AppLifecycleListener _lifecycle;
  late bool _hasWindow = widget.hasWindow;
  late final StreamSubscription<String> _links;
  ServerLink? _link;
  late final StreamSubscription<Shared> _shares;
  Shared? _shared;
  late final StreamSubscription<NotifiedChat> _presses;
  NotifiedChat? _pressed;

  @override
  void initState() {
    super.initState();
    _start(connects: _hasWindow);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    onPress(_onPress);
    onPush(_onPushed);
    onStay(_onStay);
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
    _presses = widget.pressedChats.listen((chat) {
      _pressed = chat;
      _openWaiting();
    });
  }

  int _acting = 0;
  Future<void> _leaving = Future.value();

  Future<bool> _onPress(Press press) async =>
      await _act((startup) => startup.press(press)) ?? false;

  Future<void> _onPushed(Pushed pushed) =>
      _act((startup) => startup.readPushed(pushed));

  /// The system keeps us running, so a run without a window does not leave.
  bool _stays = false;

  Future<void> _onStay() {
    _stays = true;
    return _act((startup) => startup.run());
  }

  void _tellWhetherToStay() {
    final stays = _startup?.values.of(Setting.stayConnected).value;
    unawaited(switch (stays) {
      true => stayConnected(phoneL10n().settingsStayConnected),
      false => stopStaying(),
      null => null,
    });
  }

  /// Does what the system started us for, and leaves when there is no window.
  Future<T?> _act<T extends Object>(
    Future<T?> Function(Startup startup) act,
  ) async {
    _acting++;
    try {
      await _leaving;
      if (_startup == null) _start(connects: false);
      if (_startup case final startup?) return await act(startup);
      return null;
    } finally {
      _acting--;
      if (_acting == 0 && !_hasWindow && !_stays) {
        await (_leaving = inOrder(_leaving, _leave));
      }
    }
  }

  /// Says goodbye, so that nobody sees us stay until the server misses us.
  Future<void> _leave() async {
    final startup = _startup;
    _startup = null;
    _shell.removeListener(_rememberShell);
    await startup?.close();
    await startup?.values.file.save();
  }

  Future<void> _onLifecycle(AppLifecycleState state) async {
    // Android refuses this while no window is open.
    if (_hasWindow && state == .resumed) _tellWhetherToStay();
    if (_hasWindow || state != .resumed && state != .inactive) return;
    _hasWindow = true;
    await _leaving;
    if (!mounted) return;
    setState(() {
      if (_startup case final startup?) return unawaited(startup.run());
      _start();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _openWaiting());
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
    if (_pressed case (:final server, :final chat)) {
      _pressed = null;
      if (_startup!.notifierOf(server) case final notifier?) {
        closeWhatHidesChat(context);
        unawaited(_openNotified(notifier, server, chat));
      }
    }
  }

  Future<void> _openNotified(
    ChatNotifier notifier,
    String server,
    String chat,
  ) async {
    final (:name, :goal) = await notifier.placeIn(chat);
    if (mounted) _shell.openChat(server: server, chat: name, goal: goal);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_presses.cancel());
    unawaited(_links.cancel());
    unawaited(_shares.cancel());
    unawaited(_startup?.close());
    _router.dispose();
    _shell.dispose();
    super.dispose();
  }

  void _start({bool connects = true}) {
    try {
      _startup = Startup(
        widget.folders,
        notified: _notified,
        networkChanges: widget.networkChanges,
        gateNetwork: widget.gateNetwork,
        isLookingAt: _isLookingAt,
      );
    } on FileSystemException {
      return;
    }
    _restoreShell();
    _shell.addListener(_rememberShell);
    _startup!.addListener(_openWaiting);
    _startup!.values.of(Setting.stayConnected).addListener(_tellWhetherToStay);
    if (_hasWindow) _tellWhetherToStay();
    if (connects) unawaited(_startup!.run());
  }

  bool _isLookingAt(Session session, String chat) =>
      WidgetsBinding.instance.lifecycleState == .resumed &&
      _router.state.path == '/' &&
      _shell.panes.shows(.chat) &&
      _shell.server == session.server &&
      session.fold(_shell.chat ?? '') == chat;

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
    // A chat that nobody sees must not be marked as read.
    if (!_hasWindow) return const SizedBox.shrink();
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
