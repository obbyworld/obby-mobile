import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/search/search_pane.dart';
import 'package:provider/provider.dart';

/// Searches from the chat that is open, and stays while the reader looks at
/// what it found.
class ChatSearch extends StatefulWidget {
  const new(this.shell, {super.key});

  final ShellState shell;

  @override
  State<ChatSearch> createState() => _ChatSearchState();
}

class _ChatSearchState extends State<ChatSearch> {
  late final Startup _startup = context.read();
  late final String? _chat = widget.shell.chat;
  late final Session? _session = _startup.connections?[widget.shell.server!];

  Session? _sessionOf(ChatKey chat) => _startup.connections?.sessions.value
      .where((session) => session.keyOf('').network == chat.network)
      .firstOrNull;

  /// The channel or the person, as the server spells it.
  String _nameOf(Session session, ChatKey chat) =>
      session.targets.value
          .where((it) => session.fold(it.name) == chat.target)
          .firstOrNull
          ?.name ??
      chat.target;

  void _open(Session session, SearchHit hit) => widget.shell.openChat(
    server: session.server,
    chat: _nameOf(session, hit.chat),
    side: SidePane.search,
    goal: hit,
  );

  @override
  Widget build(BuildContext context) => switch ((_session, _chat)) {
    (final session?, final chat?) => SearchPane(
      session: session,
      chat: chat,
      onOpen: _open,
      onClose: widget.shell.closeSide,
      sessionOf: _sessionOf,
      nameOf: (session, chat) => shownName(_nameOf(session, chat)),
      serverNameOf: (session) =>
          shownName(nameOfServer(_startup.values, session.server)),
      avatarsOf: (session) =>
          (_, metadata, fallback) => GatedPicture(
            server: session.server,
            address: metadata['avatar'],
            fallback: fallback,
          ),
    ),
    _ => const SizedBox.expand(),
  };
}
