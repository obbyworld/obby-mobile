import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/saved_server.dart';
import 'package:obby_mobile/app/server_news.dart';
import 'package:obby_mobile/app/shell/account_sheets.dart';
import 'package:obby_mobile/app/shell/bouncer_pane.dart';
import 'package:obby_mobile/app/shell/channel_settings.dart';
import 'package:obby_mobile/app/shell/edit_server.dart';
import 'package:obby_mobile/app/shell/nick_strip.dart';
import 'package:obby_mobile/app/shell/open_person.dart';
import 'package:obby_mobile/app/shell/own_profile.dart';
import 'package:obby_mobile/app/shell/problem_strip.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/features/channels/channel_directory.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/channel_list_pane.dart';
import 'package:obby_mobile/features/channels/name_dialog.dart';
import 'package:obby_mobile/features/encryption/encryption_actions.dart';
import 'package:obby_mobile/features/members/operators/operator_sheet.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/while_visible.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:provider/provider.dart';

/// The channels and private chats of one server. Before there is a [session]
/// it shows what we saved.
class ServerChats extends StatefulWidget {
  const new({
    required this.server,
    required this.session,
    required this.shell,
    required this.strips,
    super.key,
  });

  final String server;
  final Session? session;
  final ShellState shell;
  final List<Widget> strips;

  @override
  State<ServerChats> createState() => _ServerChatsState();
}

class _ServerChatsState extends State<ServerChats> {
  late final Startup _startup = context.read();
  StreamSubscription<void>? _events;
  ChannelDirectory? _channels;

  Session? get _session => widget.session;
  ValueStore get _values => _startup.values;
  ServerNews? get _news => _startup.news[_session];

  @override
  void initState() {
    super.initState();
    _followSession();
  }

  @override
  void didUpdateWidget(ServerChats old) {
    super.didUpdateWidget(old);
    if (old.session != _session) _followSession();
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    _channels?.onTyped = null;
    super.dispose();
  }

  ValueNotifier<T> _of<T extends Object>(Setting<T> setting) =>
      _values.of(setting, server: widget.server);

  ValueNotifier<bool> _isMuted(CaseFolded chat) =>
      _values.of(Setting.muted, server: widget.server, chat: chat);

  ValueListenable<bool> _hasDraft(CaseFolded chat) =>
      _startup.drafts.isWaiting(widget.server, chat);

  CaseFolded _fold(String name) => foldName(_values, widget.server, name);

  List<TargetSummary> get _targets => switch (_session?.targets.value) {
    final targets? when targets.isNotEmpty => targets,
    _ => savedChannels(_values, widget.server),
  };

  void _followSession() {
    unawaited(_events?.cancel());
    _channels?.onTyped = null;
    _channels = _news?.channels?..onTyped = widget.shell.findChannels;
    _events = _session?.events.expand((events) => events).listen((event) {
      if (event
          case ObbyEventModelChanged(
            change: ModelChangeNickChanged(:final from, :final to) ||
                ModelChangeChannelRenamed(:final from, :final to),
          )
          when mounted &&
              widget.shell.chat != null &&
              _fold(widget.shell.chat!) == _fold(from)) {
        closeEncryption(context);
        widget.shell.renameChat(to);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _session?.targets,
      _of(Setting.joinedChannels),
      _news?.closed,
    ]),
    builder: (context, _) {
      final closed = _news?.closed.value ?? const {};
      final targets = [
        for (final target in _targets)
          if (!closed.contains(_fold(target.name))) target,
      ];
      return ListenableBuilder(
        listenable: Listenable.merge([
          _session?.state,
          _session?.problem,
          _news?.unread,
          _news?.invites,
          _values.of(Setting.ignoreList),
          _news?.unseen,
          _of(Setting.serverName),
          _of(Setting.isEnabled),
          _of(Setting.channelTree),
          _of(Setting.pinnedChats),
          _of(Setting.showsPrivateChats),
          for (final target in targets) ...[
            _isMuted(_fold(target.name)),
            _hasDraft(_fold(target.name)),
          ],
        ]),
        builder: (context, _) =>
            WhileVisible(builder: (context) => _pane(targets)),
      );
    },
  );

  Widget _pane(List<TargetSummary> targets) {
    final chat = widget.shell.chat;
    return ChannelListPane(
      model: ChannelListModel(
        networkId: widget.server,
        networkName: nameOfServer(_values, widget.server),
        host: _of(Setting.host).value,
        isEncrypted: Endpoint.of(
          _values,
          widget.server,
          now: DateTime.now(),
        ).isSecure,
        phase: phaseOf(_startup, widget.server),
        state: _state,
        targets: targets,
        fold: _fold,
        unread: _news?.unread.value ?? const {},
        order: OrderTree.fromJson(_of(Setting.channelTree).value),
        muted: {
          for (final target in targets)
            if (_fold(target.name) case final id when _isMuted(id).value) id,
        },
        drafts: {
          for (final target in targets)
            if (_fold(target.name) case final id when _hasDraft(id).value) id,
        },
        pinned: {..._of(Setting.pinnedChats).value},
        showsDirects: _of(Setting.showsPrivateChats).value,
        hasNewNotices: _news?.unseen.value.isNew ?? false,
        hasAlerts: _news?.unseen.value.hasProblem ?? false,
        selectedId: chat == null ? null : _fold(chat),
      ),
      pictureBuilder: (context, metadata, fallback) => GatedPicture(
        server: widget.server,
        address: metadata['avatar'],
        fallback: fallback,
      ),
      onOpen: (id) => _open(_nameOf(targets, id)),
      onOrderChanged: (order) =>
          _of(Setting.channelTree).value = order.toJson(),
      onShowDirects: (shows) => _of(Setting.showsPrivateChats).value = shows,
      onAddChannel: () => unawaited(_addChannel()),
      onAddDirect: () => unawaited(_addDirect()),
      onOpenNetworkMenu: switch (_session) {
        final session? => () => _showNetworkMenu(session),
        null => null,
      },
      onOpenOwnMenu: _showOwnMenu,
      actionsFor: (id) =>
          _actionsFor(targets.firstWhere((target) => _fold(target.name) == id)),
      strips: [
        ...widget.strips,
        if ((_session, _news) case (final session?, final news?)) ...[
          ProblemStrip(session, news, widget.shell),
          NickStrip(session, news),
        ],
        for (final invite in _news?.invites.value ?? <ObbyEventInvited>[])
          if (_session?.isIgnored(
                invite.by,
                username: invite.username,
                host: invite.host,
              ) ==
              false)
            _inviteStrip(invite),
      ],
    );
  }

  ClientState get _state => switch (_session?.state.value) {
    final state? when state.me.nick.isNotEmpty => state,
    _ => savedState(_values, widget.server),
  };

  /// The notices are no chat, so they have no other name than their id.
  String _nameOf(List<TargetSummary> targets, String id) =>
      targets.where((target) => _fold(target.name) == id).firstOrNull?.name ??
      id;

  void _open(String chat) =>
      widget.shell.openChat(server: widget.server, chat: chat);

  void _close(TargetSummary target) {
    if (widget.shell.chat case final chat?
        when _fold(chat) == _fold(target.name)) {
      widget.shell.closeChat();
    }
    _news?.closeChat(target);
  }

  void _join(String channel) {
    _session?.send(CommandJoin(channel: channel));
    _open(channel);
  }

  Widget _inviteStrip(ObbyEventInvited invite) {
    final l10n = L10n.of(context);
    final channel = shownName(invite.channel);
    return ActionStrip(
      l10n.channelsInvited(channel, shownName(invite.by)),
      action: l10n.channelsJoin,
      onAction: () => _join(invite.channel),
      onDismiss: () => _news?.dismiss(invite),
    );
  }

  Future<void> _addChannel() async {
    final l10n = L10n.of(context);
    final name = await showNameDialog(
      context,
      title: l10n.channelsAddChannel,
      action: l10n.channelsJoin,
      isOnNetwork: true,
    );
    if (name == null || !mounted) return;
    final hasPrefix = _of(Setting.channelPrefixes).value.contains(name[0]);
    _join(hasPrefix ? name : '#$name');
  }

  Future<void> _addDirect() async {
    final l10n = L10n.of(context);
    final nick = await showNameDialog(
      context,
      title: l10n.channelsNickname,
      action: l10n.channelsOpenPrivateChat,
      isOnNetwork: true,
    );
    if (nick != null && mounted) _open(nick);
  }

  List<RowAction> _actionsFor(TargetSummary target) {
    final l10n = L10n.of(context);
    final id = _fold(target.name);
    final isMuted = _isMuted(id);
    final pinned = _of(Setting.pinnedChats);
    final isPinned = pinned.value.contains(id);
    return [
      if (_news?.unread.value.containsKey(id) ?? false)
        RowAction(
          label: l10n.channelsMarkRead,
          icon: Icons.done_all_rounded,
          onPressed: () => _session?.send(
            CommandMarkRead(
              target: target.name,
              atMs:
                  target.newest?.timeMs ??
                  DateTime.now().millisecondsSinceEpoch,
            ),
          ),
        ),
      if (isMuted.value)
        RowAction(
          label: l10n.channelsUnmute,
          icon: Icons.notifications_active_outlined,
          onPressed: () => isMuted.value = false,
        )
      else
        RowAction(
          label: l10n.channelsMute,
          icon: Icons.notifications_off_outlined,
          onPressed: () => isMuted.value = true,
        ),
      RowAction(
        label: target.isChannel
            ? l10n.channelsCopyName
            : l10n.channelsCopyNickname,
        icon: Icons.copy_rounded,
        onPressed: () => _copy(target.name),
      ),
      if (!target.isChannel)
        RowAction(
          label: isPinned ? l10n.channelsUnpin : l10n.channelsPin,
          icon: Icons.push_pin_outlined,
          onPressed: () => pinned.value = [
            for (final other in pinned.value)
              if (other != id) other,
            if (!isPinned) id,
          ],
        ),
      if (!target.isChannel &&
          !isPinned &&
          target.encryption is EncryptionStateNone)
        RowAction(
          label: l10n.channelsCloseChat,
          icon: Icons.close_rounded,
          onPressed: () => _close(target),
        ),
      if (target.isChannel && _session != null) ...[
        RowAction(
          label: l10n.channelSettings,
          icon: Icons.tune_rounded,
          onPressed: () =>
              openChannelSettings(context, widget.server, target.name),
        ),
        RowAction(
          label: l10n.channelsLeave,
          icon: Icons.logout_rounded,
          isDanger: true,
          onPressed: () => _session?.send(CommandPart(channel: target.name)),
        ),
      ],
    ];
  }

  void _copy(String text) =>
      unawaited(Clipboard.setData(ClipboardData(text: text)));

  void _showNetworkMenu(Session session) {
    final l10n = L10n.of(context);
    final phase = phaseOf(_startup, widget.server);
    final bouncer = _of(Setting.bouncer).value;
    final isBouncer = _news?.networks.isBouncer ?? false;
    final control = _startup.connections?[bouncer];
    final network = _startup.news[control]?.networks.all
        .where((it) => it.id == _of(Setting.bouncerNetwork).value)
        .firstOrNull;
    final together = sessionsWith(_startup, widget.server);
    unawaited(
      showRowSheet(
        context,
        title: shownName(nameOfServer(_values, widget.server)),
        actions: [
          RowAction(
            label: isBouncer ? l10n.bouncerNetworks : l10n.browseFind,
            icon: isBouncer ? Icons.hub_outlined : Icons.travel_explore_rounded,
            onPressed: widget.shell.findChannels,
          ),
          if (session.state.value.bots.any((bot) => bot.status != .deleted))
            RowAction(
              label: l10n.botsTitle,
              icon: Icons.smart_toy_outlined,
              onPressed: () => showBots(context, widget.shell, session),
            ),
          if (bouncer.isEmpty)
            RowAction(
              label: l10n.serverEdit,
              icon: Icons.edit_outlined,
              onPressed: () => editServer(context, session),
            )
          else if (network != null)
            RowAction(
              label: l10n.bouncerEditNetwork,
              icon: Icons.edit_outlined,
              onPressed: () =>
                  openNetworkForm(context, widget.shell, control!, network),
            ),
          if (together.length > 1)
            RowAction(
              label: l10n.bouncerColour,
              icon: Icons.palette_outlined,
              onPressed: () => openGroupColour(context, _values, widget.server),
            ),
          if (phase == ConnectionPhase.disconnected)
            RowAction(
              label: l10n.channelsReconnect,
              icon: Icons.sync_rounded,
              onPressed: () {
                for (final session in together) {
                  session.connect();
                }
              },
            )
          else
            RowAction(
              label: l10n.channelsDisconnect,
              icon: Icons.power_settings_new_rounded,
              onPressed: () {
                for (final session in together) {
                  session.disconnect();
                }
              },
            ),
          // Only the bouncer can remove a network, or it comes back.
          if (bouncer.isEmpty ||
              control?.state.value.phase == ConnectionPhase.registered)
            RowAction(
              label: bouncer.isEmpty ? l10n.serverRemove : l10n.bouncerRemove,
              icon: Icons.delete_outline_rounded,
              isDanger: true,
              onPressed: () => removeServer(context, widget.shell, session),
            ),
        ],
      ),
    );
  }

  List<RowAction> _accountActions(
    Session session, {
    required bool isConnected,
  }) {
    final l10n = L10n.of(context);
    final isLoggedIn = session.state.value.me.account != null;
    bool offers(String name) => capabilityOf(session, name) != null;
    return [
      if (!isLoggedIn && offers(registration))
        RowAction(
          label: l10n.accountRegister,
          icon: Icons.person_add_alt_rounded,
          onPressed: () => openRegistration(context, session),
        ),
      if (isLoggedIn && offers(recovery))
        RowAction(
          label: l10n.accountChangePassword,
          icon: Icons.password_rounded,
          onPressed: () => openChangePassword(context, session),
        ),
      if (isLoggedIn && offers(twoFactor))
        RowAction(
          label: l10n.twoFactorTitle,
          icon: Icons.phonelink_lock_rounded,
          onPressed: () => openTwoFactor(context, session),
        ),
      if (_of(Setting.bouncer).value.isEmpty &&
          (offers('sasl') || !isConnected))
        RowAction(
          label: isLoggedIn ? l10n.loginOther : l10n.loginLogIn,
          icon: Icons.login_rounded,
          onPressed: () => openLogin(context, session),
        ),
      if (isConnected && !session.isOperator)
        RowAction(
          label: l10n.operatorLogIn,
          icon: Icons.admin_panel_settings_outlined,
          onPressed: () => showOperatorSheet(context, session),
        ),
    ];
  }

  void _showOwnMenu() {
    final l10n = L10n.of(context);
    final session = _session;
    final me = _state.me;
    final isConnected =
        phaseOf(_startup, widget.server) == ConnectionPhase.registered;
    final away = _values.of(Setting.awayMessage).value;
    unawaited(
      showRowSheet(
        context,
        title: shownName(me.nick),
        subtitle: switch (me.account) {
          final account? when isConnected => l10n.accountLoggedInAs(
            shownName(account),
          ),
          _ => '',
        },
        actions: [
          if (session != null && isConnected)
            if (me.away == null)
              RowAction(
                label: l10n.channelsSetAway,
                icon: Icons.nightlight_round,
                onPressed: () => session.send(
                  CommandSetAway(
                    message: away.isEmpty ? l10n.channelsAway : away,
                  ),
                ),
              )
            else
              RowAction(
                label: l10n.channelsSetBack,
                icon: Icons.circle,
                onPressed: () => session.send(const CommandSetAway()),
              ),
          if (isConnected)
            RowAction(
              label: l10n.profileEdit,
              icon: Icons.badge_outlined,
              onPressed: () => editProfile(context, widget.server),
            ),
          RowAction(
            label: l10n.channelsCopyNickname,
            icon: Icons.copy_rounded,
            onPressed: () => _copy(me.nick),
          ),
          if (session != null)
            ..._accountActions(session, isConnected: isConnected),
          RowAction(
            label: l10n.settingsTitle,
            icon: Icons.settings_outlined,
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
    );
  }
}
