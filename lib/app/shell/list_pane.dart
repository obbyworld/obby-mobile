import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/home_pane.dart';
import 'package:obby_mobile/app/shell/saved_servers.dart';
import 'package:obby_mobile/app/shell/server_chats.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/shell/start_strip.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:provider/provider.dart';

/// Every server, and beside them the chats of the open one.
class ListPane extends StatelessWidget {
  const new(this.shell, {super.key});

  final ShellState shell;

  @override
  Widget build(BuildContext context) {
    final startup = context.watch<Startup>();
    final connections = startup.connections;
    final strips = [
      if (startup.problem case final problem?) StartStrip(startup, problem),
    ];
    return ListenableBuilder(
      listenable: Listenable.merge([shell, connections?.sessions]),
      builder: (context, _) => Row(
        children: [
          SavedServers(shell),
          Expanded(
            child: switch (shell.server) {
              final server? => ServerChats(
                key: ValueKey(server),
                server: server,
                session: connections?[server],
                shell: shell,
                strips: strips,
              ),
              null => HomePane(shell, strips: strips),
            },
          ),
        ],
      ),
    );
  }
}
