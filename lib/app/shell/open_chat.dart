import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/server_news.dart';
import 'package:obby_mobile/app/shell/account_sheets.dart';
import 'package:obby_mobile/app/shell/bouncer_pane.dart';
import 'package:obby_mobile/app/shell/channel_settings.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/app/shell/chat_media.dart';
import 'package:obby_mobile/app/shell/join_channel.dart';
import 'package:obby_mobile/app/shell/open_person.dart';
import 'package:obby_mobile/app/shell/playing_strip.dart';
import 'package:obby_mobile/app/shell/problem_strip.dart';
import 'package:obby_mobile/app/shell/server_link.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/channel_browser.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/chat/chat_view.dart';
import 'package:obby_mobile/features/chat/composer/composer.dart';
import 'package:obby_mobile/features/chat/composer/typed_command.dart';
import 'package:obby_mobile/features/chat/notices_view.dart';
import 'package:obby_mobile/features/chat/outgoing_strip.dart';
import 'package:obby_mobile/features/chat/topic_sheet.dart';
import 'package:obby_mobile/features/encryption/encryption_lock.dart';
import 'package:obby_mobile/features/encryption/encryption_sheet.dart';
import 'package:obby_mobile/features/encryption/encryption_strip.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/panes/while_visible.dart';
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
        (final server?, final chat?) => _Chat(
          shell,
          server: server,
          chat: chat,
        ),
        (final server?, null) => _NoChat(shell, server),
        (null, _) => const SizedBox.expand(),
      },
    ),
  );
}

class _Chat extends StatelessWidget {
  const new(this.shell, {required this.server, required this.chat});

  final ShellState shell;
  final String server;
  final String chat;

  /// A phone on its side with the keyboard open has less, and we need all of it
  /// for the text field.
  static const _leastWithHeader = 200.0;

  /// Large text makes a question under the header long, so it scrolls.
  static const _leastForChat = 120.0;

  bool get _isNotices => chat == ChannelListModel.noticesId;

  @override
  Widget build(BuildContext context) {
    final startup = context.watch<Startup>();
    final connections = startup.connections;
    return ListenableBuilder(
      listenable: Listenable.merge([connections?.sessions]),
      builder: (context, _) {
        final session = connections?[server];
        final header = ListenableBuilder(
          listenable: Listenable.merge([
            session?.targetOf(chat),
            session?.state,
            session?.problem,
            session?.keys,
            session?.encryptionRequests,
            startup.calls.current,
          ]),
          builder: (context, _) => Column(
            children: [
              _buildHeader(context, startup, session),
              if (session != null &&
                  _isPrivate(session) &&
                  session.state.value.phase == .registered)
                _buildEncryption(context, session),
            ],
          ),
        );
        final below = Column(
          children: [
            PlayingStrip(shell),
            if (session != null) OutgoingStrip(session.outbox, chat),
            if ((session, startup.news[session]) case (
              final session?,
              final news?,
            )) ...[
              // The list says it too, where it stays beside the chat.
              if (!PaneScope.of(context).listDocked)
                ProblemStrip(session, news, shell),
              RefusedStrip(session, news, channel: chat, onOpen: _open),
            ],
            Expanded(
              child: switch ((session, startup.news[session])) {
                (_, final news?) when _isNotices => NoticesView(
                  key: ValueKey(news),
                  notices: news.notices,
                  onSeen: news.markNoticesSeen,
                  onIrcLink: (link) => openServerLink(context, shell, link),
                ),
                (final session?, final news) when !_isNotices =>
                  ValueListenableBuilder(
                    valueListenable: session.clearings,
                    builder: (context, clearings, _) =>
                        _buildChat(context, session, news, clearings),
                  ),
                _ => const SizedBox.expand(),
              },
            ),
          ],
        );
        // The keyboard comes and goes in many steps, and we build neither part
        // again for them.
        return LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              if (constraints.maxHeight >= _leastWithHeader)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight - _leastForChat,
                  ),
                  child: SingleChildScrollView(child: header),
                ),
              Expanded(
                child: HeaderHidden(
                  isHidden: constraints.maxHeight < _leastWithHeader,
                  child: below,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildChat(
    BuildContext context,
    Session session,
    ServerNews? news,
    int clearings,
  ) {
    final id = session.fold(chat);
    final media = news == null
        ? null
        : ChatMedia(news.media, context.read<Startup>().player, id);
    return ChatView(
      key: ValueKey((session, id, clearings)),
      session: session,
      chat: chat,
      unread: news?.unread,
      notices: news?.notices,
      mediaChanges: news?.media,
      media: media?.show,
      loaderOf: media?.loaderAt,
      fileActions: media?.actionsFor,
      thumbnail: media?.thumbnailOf,
      previewImages: media?.previewImage,
      emoji: media?.emoji,
      onClosed: media?.close,
      avatars: _picture,
      onPerson: (nick) => openPerson(context, shell, session, nick),
      onLogin: () => unawaited(openLogin(context, session)),
      onSound: context.read<Startup>().player.quiet,
      onIrcLink: (link) => openServerLink(context, shell, link),
      onOpen: _open,
      goal: shell.goal,
      line: shell.line,
      onShowNotices: () => _open(ChannelListModel.noticesId),
      lock: _isPrivate(session)
          ? ListenableBuilder(
              listenable: Listenable.merge([
                session.targetOf(chat),
                session.state,
                session.keys,
              ]),
              builder: (context, _) =>
                  _buildLock(context, session, session.targetOf(chat).value) ??
                  const SizedBox.shrink(),
            )
          : null,
      channelAction: (channel) =>
          () => openChannel(shell, session, channel),
    );
  }

  /// Whether the chat is with a person, who could encrypt it with us.
  bool _isPrivate(Session session) =>
      !_isNotices &&
      !session.isChannel(chat) &&
      !isService(chat) &&
      session.fold(chat) != session.fold(session.state.value.me.nick);

  Widget _buildEncryption(BuildContext context, Session session) {
    final target = session.targetOf(chat).value;
    final isRefused =
        session.encryptionRequests.value[session.fold(chat)]?.isRefused ??
        false;
    return EncryptionStrip(
      target?.encryption ?? const EncryptionStateNone(),
      keys: session.keys.value,
      nick: target?.name ?? chat,
      theirNumber: target?.safetyNumber,
      send: (command) => session.send(command, chat: chat),
      onVerify: () => showEncryptionSheet(context, session, chat),
      onTryAgain: isRefused ? () => session.encryptAgain(chat) : null,
      onGiveUp: () => session.giveUpEncrypting(chat),
    );
  }

  Widget? _buildLock(
    BuildContext context,
    Session session,
    TargetSummary? target,
  ) => switch (session.targetOf(chat).value) {
    _ when !_isPrivate(session) => null,
    // Without a connection we may not know yet how the chat stands.
    null when session.state.value.phase != .registered => null,
    _ => EncryptionLock(
      target?.encryption ?? const EncryptionStateNone(),
      keys: session.keys.value,
      nick: target?.name ?? chat,
      onPressed: () => showEncryptionSheet(context, session, chat),
    ),
  };

  Widget _buildHeader(BuildContext context, Startup startup, Session? session) {
    if (_isNotices) {
      return ChatHeader.titled(
        L10n.of(context).channelsNotices,
        icon: Icons.dns_outlined,
      );
    }
    final id = foldName(startup.values, server, chat);
    final target =
        session?.targetOf(chat).value ??
        savedTarget(startup.values, server, chat);
    return ChatHeader(
      target: target,
      id: id,
      phase: phaseOf(startup, server),
      onSearch: session == null ? null : () => shell.openSide(SidePane.search),
      onMembers: session != null && target.isChannel
          ? () => shell.openSide(SidePane.members)
          : null,
      onCall: session != null && startup.calls.canJoin(session, target)
          ? () {
              startup.calls.join(session, target.name);
              unawaited(context.push('/call'));
            }
          : null,
      lock: session == null ? null : _buildLock(context, session, target),
      pictures: _picture,
      onTap: session == null
          ? null
          : target.isChannel
          ? () => unawaited(
              showTopicSheet(
                context,
                channel: target,
                onSettings: () => openChannelSettings(context, server, chat),
                onIrcLink: (link) {
                  Navigator.of(context, rootNavigator: true).pop();
                  openServerLink(context, shell, link);
                },
              ),
            )
          : () => openPerson(context, shell, session, chat),
    );
  }

  Widget _picture(
    BuildContext context,
    Map<String, String> metadata,
    Widget fallback,
  ) => GatedPicture(
    server: server,
    address: metadata['avatar'],
    fallback: fallback,
  );

  void _open(String chat) => shell.openChat(server: server, chat: chat);
}

/// What there is to open while no chat is: the channels of a server, or the
/// networks of a bouncer.
class _NoChat extends StatelessWidget {
  const new(this.shell, this.server);

  final ShellState shell;
  final String server;

  @override
  Widget build(BuildContext context) {
    final startup = context.watch<Startup>();
    final l10n = L10n.of(context);
    final greeting = _Greeting(nameOfServer(startup.values, server));
    return ListenableBuilder(
      listenable: Listenable.merge([startup.connections?.sessions]),
      builder: (context, _) {
        final session = startup.connections?[server];
        final news = startup.news[session];
        return ListenableBuilder(
          listenable: Listenable.merge([session?.state, session?.targets]),
          builder: (context, _) => WhileVisible(
            builder: (context) {
              final isBouncer = news?.networks.isBouncer ?? false;
              return Column(
                children: [
                  ChatHeader.titled(
                    isBouncer ? l10n.bouncerNetworks : l10n.browseFind,
                    icon: isBouncer ? Icons.hub_outlined : Icons.search_rounded,
                  ),
                  PlayingStrip(shell),
                  Expanded(
                    child: switch ((session, news)) {
                      (final session?, final news?) when isBouncer =>
                        BouncerPane(shell, session, news.networks),
                      (final session?, final news?) => ChannelBrowser(
                        key: ValueKey(session),
                        directory: news.channels,
                        state: session.state.value,
                        isJoined: (channel) => isJoined(session, channel),
                        onOpen: (channel) =>
                            openChannel(shell, session, channel),
                        failureText: failureText,
                        header: greeting,
                      ),
                      _ => greeting,
                    },
                  ),
                ],
              );
            },
          ),
        );
      },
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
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
    );
  }
}
