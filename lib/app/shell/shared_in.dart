import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/shell/add_server.dart';
import 'package:obby_mobile/app/shell/server_link.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/engine/outbox.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/file_problem_text.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:provider/provider.dart';

/// Asks for the chat that gets what another app [shared], and puts it in the
/// draft there. Only the reader sends it.
Future<void> takeShared(
  BuildContext context,
  ShellState shell,
  Shared shared,
) async {
  final drafts = context.read<Startup>().drafts;
  closeWhatHidesChat(context);
  final to = await showObbyListSheet<(Session, String)>(
    context,
    title: L10n.of(context).shareTo,
    name: linkRoute,
    builder: (_, scroll) => _Chats(shared, scroll),
  );
  final (:files, :text, isComplete: _) = shared;
  if (to == null) return deleteReceived(files);
  final (session, chat) = to;
  shell.openChat(server: session.server, chat: chat);
  if (files.isNotEmpty) unawaited(session.outbox.attach(chat, files));
  if (text.isNotEmpty) {
    drafts.add(
      session.server,
      session.fold(chat),
      Draft(text: text),
      isKept: await session.isKept(chat),
    );
  }
}

/// The chats of every server, in the order of the lists that show them.
class _Chats extends StatefulWidget {
  const new(this.shared, this.scroll);

  final Shared shared;
  final ScrollController scroll;

  @override
  State<_Chats> createState() => _ChatsState();
}

class _ChatsState extends State<_Chats> {
  late final Startup _startup = context.read();
  String _wanted = '';

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _startup.connections!.sessions,
    builder: (context, sessions, _) => ListenableBuilder(
      listenable: Listenable.merge([
        for (final session in sessions) ...[session.targets, session.state],
      ]),
      builder: (context, _) {
        final (:files, :text, :isComplete) = widget.shared;
        final rows = [
          if (!isComplete) _buildIncomplete(),
          if (files.isNotEmpty || text.isNotEmpty) ...[
            _buildSearch(),
            for (final session in sessions) ..._rowsOf(session),
          ],
        ];
        return ListView.builder(
          controller: widget.scroll,
          itemCount: rows.length,
          itemBuilder: (_, index) => rows[index],
        );
      },
    ),
  );

  Widget _buildIncomplete() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Text(
      L10n.of(context).shareIncomplete,
      style: TextStyle(color: ObbyColors.of(context).danger),
    ),
  );

  Widget _buildSearch() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: TextField(
      autocorrect: false,
      onChanged: (text) => setState(() => _wanted = text),
      decoration: InputDecoration(
        hintText: L10n.of(context).channelsSearch,
        prefixIcon: const Icon(Icons.search_rounded),
      ),
    ),
  );

  List<Widget> _rowsOf(Session session) {
    final values = _startup.values;
    final closed = _startup.news[session]?.closed.value ?? const {};
    final wanted = _wanted.trim().toLowerCase();
    final targets = switch (session.targets.value) {
      [] => savedChannels(values, session.server),
      final targets => targets,
    };
    final chats = [
      for (final target in targets)
        if (!closed.contains(session.fold(target.name)) &&
            target.name.toLowerCase().contains(wanted))
          _buildChat(session, target),
    ];
    return [
      if (chats.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            shownName(nameOfServer(values, session.server)),
            style: Theme.of(context).textTheme.labelMedium!
                .copyWith(color: ObbyColors.of(context).muted),
          ),
        ),
      ...chats,
    ];
  }

  Widget _buildChat(Session session, TargetSummary chat) {
    final sending = session.outbox.sendingTo(chat.name);
    final takesIt = widget.shared.files.isEmpty || sending == .offered;
    return ListTile(
      enabled: takesIt,
      title: Text(
        shownName(chat.name),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: takesIt
          ? null
          : Text(textOfFileProblem(NoFilesHere(sending), L10n.of(context))),
      onTap: () => Navigator.pop(context, (session, chat.name)),
    );
  }
}
