import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/mini_player.dart';
import 'package:provider/provider.dart';

/// What plays in a chat that is not open, or further up in the open one.
class PlayingStrip extends StatelessWidget {
  const new(this.shell, {this.isBesideMessage = true, super.key});

  final ShellState shell;
  final bool isBesideMessage;

  @override
  Widget build(BuildContext context) {
    final startup = context.read<Startup>();
    return MiniPlayer(
      startup.player,
      isBesideMessage: isBesideMessage,
      onShow: (playable) => _show(startup, playable),
    );
  }

  void _show(Startup startup, Playable playable) {
    final Playable(:server, :chat, :media) = playable;
    final session = startup.connections?[server];
    if (session == null) return;
    shell.openChat(
      server: server,
      chat: session.targetOf(chat).value?.name ?? chat,
      goal: (
        chat: session.keyOf(chat),
        message: SavedMessage(id: 0, message: media.message),
      ),
    );
  }
}
