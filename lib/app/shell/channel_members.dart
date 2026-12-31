import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/shell/person_menu.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/features/members/member_list.dart';
import 'package:provider/provider.dart';

/// Everyone in the open channel.
class ChannelMembers extends StatelessWidget {
  const new(this.shell, {super.key});

  final ShellState shell;

  @override
  Widget build(BuildContext context) {
    final connections = context.watch<Startup>().connections;
    return ListenableBuilder(
      listenable: Listenable.merge([connections?.sessions]),
      builder: (context, _) =>
          switch ((connections?[shell.server ?? ''], shell.chat)) {
            (final session?, final chat?) => MemberList(
              key: ValueKey((session, session.fold(chat))),
              session: session,
              channel: chat,
              pictures: (_, metadata, fallback) => GatedPicture(
                server: session.server,
                address: metadata['avatar'],
                fallback: fallback,
              ),
              onClose: shell.closeSide,
              onPerson: (nick) => showPersonMenu(context, shell, session, nick),
            ),
            _ => const SizedBox.expand(),
          },
    );
  }
}
