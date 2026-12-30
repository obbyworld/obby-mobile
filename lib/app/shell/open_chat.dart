import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/chat/chat_view.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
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
      // Where we write keeps its own distance.
      bottom: shell.chat == null,
      child: switch ((shell.server, shell.chat)) {
        (final server?, final chat?) => Column(
          children: [
            _Header(chat),
            Expanded(
              child: _Messages(shell, server: server, chat: chat),
            ),
          ],
        ),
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

/// The messages of [chat], once we could read our files.
class _Messages extends StatelessWidget {
  const new(this.shell, {required this.server, required this.chat});

  final ShellState shell;
  final String server;
  final String chat;

  @override
  Widget build(BuildContext context) {
    final connections = context.watch<Startup>().connections;
    if (connections == null || chat == ChannelListModel.noticesId) {
      return const SizedBox.expand();
    }
    return ValueListenableBuilder(
      valueListenable: connections.sessions,
      builder: (context, _, _) => switch (connections[server]) {
        final session? => ChatView(
          key: ValueKey((session, session.fold(chat))),
          session: session,
          chat: chat,
          unread: context.read<Startup>().news[session]?.unread,
          avatars: (context, metadata, fallback) => GatedPicture(
            server: server,
            address: metadata['avatar'],
            fallback: fallback,
          ),
          onPerson: (nick) => _showPerson(context, nick),
          onIrcLink: (link) => _showServerLink(context, link),
          onOpen: _open,
          channelAction: (channel) =>
              () => _openChannel(session, channel),
        ),
        null => const SizedBox.expand(),
      },
    );
  }

  void _open(String chat) => shell.openChat(server: server, chat: chat);

  void _openChannel(Session session, String channel) {
    final id = session.fold(channel);
    if (!session.targets.value.any((it) => session.fold(it.name) == id)) {
      session.send(CommandJoin(channel: channel));
    }
    _open(channel);
  }

  void _showPerson(BuildContext context, String nick) {
    final l10n = L10n.of(context);
    unawaited(
      showRowSheet(
        context,
        title: shownName(nick),
        actions: [
          RowAction(
            label: l10n.channelsOpenPrivateChat,
            icon: Icons.chat_bubble_outline_rounded,
            onPressed: () => _open(nick),
          ),
          RowAction(
            label: l10n.channelsCopyNickname,
            icon: Icons.copy_rounded,
            onPressed: () => _copy(nick),
          ),
        ],
      ),
    );
  }

  void _showServerLink(BuildContext context, ServerLink link) => unawaited(
    showRowSheet(
      context,
      title: link.label,
      actions: [
        RowAction(
          label: L10n.of(context).chatCopyLink,
          icon: Icons.copy_rounded,
          onPressed: () => _copy(link.address),
        ),
      ],
    ),
  );

  void _copy(String text) =>
      unawaited(Clipboard.setData(ClipboardData(text: text)));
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
