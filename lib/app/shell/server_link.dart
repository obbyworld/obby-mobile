import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/shell/add_server.dart';
import 'package:obby_mobile/app/shell/join_channel.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// Shows where a link leads. Anybody can write one, so it never connects or
/// joins before the reader taps a button that says so.
void openServerLink(BuildContext context, ShellState shell, ServerLink link) {
  final startup = context.read<Startup>();
  final server = _savedServerOf(startup.values, link, open: shell.server);
  final session = server == null ? null : startup.connections?[server];
  closeWhatHidesChat(context);
  if (session == null) return addServer(context, shell, link: link);

  if (link.channels.isEmpty) {
    shell
      ..openServer(session.server)
      ..panes.show(Pane.list);
  } else {
    openOrAskToJoin(context, shell, session, link.channels);
  }
}

bool _holdsText(PopupRoute<Object?> route) {
  var holdsText = false;
  void look(Element element) {
    holdsText =
        holdsText ||
        switch (element.widget) {
          EditableText(:final controller) => controller.text.isNotEmpty,
          _ => false,
        };
    if (!holdsText) element.visitChildren(look);
  }

  route.subtreeContext?.visitChildElements(look);
  return holdsText;
}

/// What comes from outside takes the place of what came before it, and of what
/// hides the chat it leads to, unless the reader has typed something there.
void closeWhatHidesChat(BuildContext context) {
  for (final pages in [
    Navigator.of(context, rootNavigator: true),
    Navigator.of(context),
  ]) {
    pages.popUntil(
      (route) =>
          route.isFirst ||
          route.popDisposition == RoutePopDisposition.doNotPop ||
          route is PopupRoute &&
              route.settings.name != linkRoute &&
              _holdsText(route),
    );
  }
}

/// Opens the first of [channels], after the reader agreed to join those that we
/// are not in.
void openOrAskToJoin(
  BuildContext context,
  ShellState shell,
  Session session,
  List<String> channels,
) {
  final values = context.read<Startup>().values;
  final server = session.server;
  final saved = values
      .of(Setting.joinedChannels, server: server)
      .value
      .map(session.fold)
      .toSet();
  final missing = [
    for (final channel in channels)
      if (!saved.contains(session.fold(channel)) && !isJoined(session, channel))
        channel,
  ];
  void open() => shell.openChat(server: server, chat: channels.first);
  if (missing.isEmpty) return open();
  unawaited(
    showObbySheet<void>(
      context,
      name: linkRoute,
      title: shownName(nameOfServer(values, server)),
      child: _JoinChannels(missing, () {
        unawaited(joinChannels(session, missing));
        if (session.state.value.phase == ConnectionPhase.disconnected) {
          session.connect();
        }
        open();
      }),
    ),
  );
}

/// The saved server that [link] means. A link may leave out what we save, but
/// it never brings a login to another port or takes its encryption away.
String? _savedServerOf(ValueStore values, ServerLink link, {String? open}) {
  final ServerLink(:host, :port, :isSecure) = link;
  final address = addressOf(host: host, port: port, webSocketPath: '');
  final encrypted = addressOf(host: host, port: 6697, webSocketPath: '');
  bool isMeant(String server) {
    final saved = networkOf(values, server).address;
    return saved == address ||
        !isSecure &&
            port == 6667 &&
            saved == encrypted &&
            values.of(Setting.isSecure, server: server).value;
  }

  final servers = values.of(Setting.servers).value;
  return [
    if (servers.contains(open)) open!,
    ...servers,
  ].firstWhereOrNull(isMeant);
}

class _JoinChannels extends StatelessWidget {
  const new(this.channels, this.onJoin);

  final List<String> channels;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        for (final channel in channels)
          Text(
            shownName(channel),
            style: Theme.of(context).textTheme.bodyLarge!.mono,
          ),
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            onJoin();
          },
          child: Text(L10n.of(context).channelsJoin),
        ),
      ],
    ),
  );
}
