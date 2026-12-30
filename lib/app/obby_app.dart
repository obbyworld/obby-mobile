import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/router.dart';
import 'package:obby_mobile/app/shell/app_shell.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

class ObbyApp extends StatefulWidget {
  const new({super.key});

  @override
  State<ObbyApp> createState() => _ObbyAppState();
}

class _ObbyAppState extends State<ObbyApp> with SingleTickerProviderStateMixin {
  late final ShellState _shell = ShellState(vsync: this);
  late final GoRouter _router = obbyRouter(
    shell: AppShell(
      state: _shell,
      list: const SizedBox.expand(),
      chat: const SizedBox.expand(),
      side: (side) => const SizedBox.expand(),
    ),
  );

  @override
  void dispose() {
    _router.dispose();
    _shell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Obby',
    theme: obbyTheme(Brightness.light),
    darkTheme: obbyTheme(Brightness.dark),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    routerConfig: _router,
  );
}
