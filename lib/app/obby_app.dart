import 'dart:async';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/router.dart';
import 'package:obby_mobile/app/shell/app_shell.dart';
import 'package:obby_mobile/app/shell/list_pane.dart';
import 'package:obby_mobile/app/shell/open_chat.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

class ObbyApp extends StatefulWidget {
  const new(
    this.folders, {
    this.networkChanges = const Stream.empty(),
    super.key,
  });

  final AppFolders folders;
  final Stream<void> networkChanges;

  @override
  State<ObbyApp> createState() => ObbyAppState();
}

class ObbyAppState extends State<ObbyApp> with SingleTickerProviderStateMixin {
  /// Null while the system refuses to read the settings.
  Startup? get startup => _startup;
  Startup? _startup;

  late final ShellState _shell = ShellState(vsync: this);
  late final GoRouter _router = obbyRouter(
    shell: AppShell(
      state: _shell,
      list: ListPane(_shell),
      chat: OpenChat(_shell),
      side: (side) => const SizedBox.expand(),
    ),
  );

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    unawaited(_startup?.close());
    _router.dispose();
    _shell.dispose();
    super.dispose();
  }

  void _start() {
    try {
      _startup = Startup(widget.folders, networkChanges: widget.networkChanges);
    } on FileSystemException {
      return;
    }
    _openLastChat();
    _shell.addListener(_rememberChat);
    unawaited(_startup!.run());
  }

  void _openLastChat() {
    final values = _startup!.values;
    final server = values.of(Setting.openServer).value;
    if (!values.of(Setting.servers).value.contains(server)) return;
    final chat = values.of(Setting.openChat, server: server).value;
    if (chat.isEmpty) {
      _shell.openServer(server);
    } else {
      _shell.openChat(server: server, chat: chat);
    }
  }

  void _rememberChat() {
    final values = _startup!.values;
    final server = _shell.server;
    values.of(Setting.openServer).value = server ?? '';
    if (server == null) return;
    values.of(Setting.openChat, server: server).value = _shell.chat ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final startup = _startup;
    final app = MaterialApp.router(
      title: 'Obby',
      debugShowCheckedModeBanner: false,
      theme: obbyTheme(Brightness.light),
      darkTheme: obbyTheme(Brightness.dark),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      routerConfig: _router,
      builder: (context, shell) =>
          startup == null ? _Unreadable(() => setState(_start)) : shell!,
    );
    return startup == null
        ? app
        : MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: startup),
              Provider.value(value: startup.values),
              Provider.value(value: startup.drafts),
            ],
            child: app,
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
