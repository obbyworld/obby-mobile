import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/shell/add_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/features/servers/discover.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:provider/provider.dart';

/// Beside the servers while none of them is open.
class HomePane extends StatelessWidget {
  const new(this.shell, {required this.strips, super.key});

  final ShellState shell;
  final List<Widget> strips;

  @override
  Widget build(BuildContext context) {
    final list = context.read<Startup>().publicServers;
    return Material(
      color: ObbyColors.of(context).pane,
      child: SafeArea(
        left: false,
        right: false,
        bottom: false,
        child: Discover(
          list: list,
          strips: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: IconButton(
                tooltip: L10n.of(context).settingsTitle,
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => context.push('/settings'),
              ),
            ),
            ...strips,
          ],
          pictureBuilder: (address, fallback) => GatedPicture(
            server: 'icons of public servers',
            address: address,
            trustedOrigins: ['${list.base}'],
            fallback: fallback,
          ),
          onOpen: (server) => addServer(context, shell, picked: server),
        ),
      ),
    );
  }
}
