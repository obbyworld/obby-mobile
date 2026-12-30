import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// The open chat, or a greeting while there is none.
class OpenChat extends StatelessWidget {
  const new(this.shell, {super.key});

  final ShellState shell;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shell,
    builder: (context, _) => SafeArea(
      child: switch ((shell.server, shell.chat)) {
        (_?, final chat?) => _Header(chat),
        (final server?, null) => _Greeting(
          nameOfServer(context.read<Startup>().values, server),
        ),
        (null, _) => const SizedBox.expand(),
      },
    ),
  );
}

class _Header extends StatelessWidget {
  const new(this.chat);

  final String chat;

  @override
  Widget build(BuildContext context) {
    final panes = PaneScope.of(context);
    final name = chat == ChannelListModel.noticesId
        ? L10n.of(context).channelsNotices
        : shownName(chat);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Row(
          children: [
            if (panes.listDocked)
              const SizedBox(width: 16)
            else
              BackButton(onPressed: panes.controller.back),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge!.mono,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Greeting extends StatelessWidget {
  const new(this.network);

  final String network;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          spacing: 8,
          children: [
            Text(
              l10n.homeWelcome(shownName(network)),
              textAlign: TextAlign.center,
              style: text.headlineSmall,
            ),
            Text(
              l10n.homePickChannel,
              textAlign: TextAlign.center,
              style: text.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
