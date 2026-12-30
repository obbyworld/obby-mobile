import 'dart:async';

import 'package:material_ui/material_ui.dart' hide ScrollPosition;
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/chat_history.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/composer/composer.dart';
import 'package:obby_mobile/features/chat/gap_row.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/features/chat/waiting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/after_wait.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/piece_spans.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/timeline/timeline.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_jump_buttons.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:provider/provider.dart';

/// What was said in one chat. Give it a key of the server and the chat.
class ChatView extends StatefulWidget {
  const new({
    required this.session,
    required this.chat,
    required this.avatars,
    required this.onPerson,
    required this.onIrcLink,
    required this.onOpen,
    this.previewImages,
    this.emoji,
    this.pictures,
    this.channelAction,
    super.key,
  });

  final Session session;

  /// The channel or the person, as the server spells it.
  final String chat;

  final AvatarBuilder avatars;
  final ValueChanged<String> onPerson;
  final ValueChanged<ServerLink> onIrcLink;

  /// Opens another chat of the same server.
  final ValueChanged<String> onOpen;
  final PictureBuilder? previewImages;
  final PictureBuilder? emoji;
  final PictureBuilder? pictures;
  final VoidCallback? Function(String channel)? channelAction;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  /// The message that the next one replies to.
  final _answering = ValueNotifier<ChatMessage?>(null);
  late final ValueStore _values = context.read();
  late final AppLifecycleListener _lifecycle;
  late final Listenable _settings = Listenable.merge([
    _values.of(Setting.showEvents),
    _values.of(Setting.showJoinsParts),
    _values.of(Setting.showQuits),
    _values.of(Setting.showKicks),
    _values.of(Setting.showNickChanges),
    _values.of(Setting.highlightMentions),
    _values.of(Setting.mentionWords),
    _values.of(Setting.renderMarkdown),
    _values.of(Setting.swipeToReply),
  ]);
  ChatHistory? _history;
  late ChatScope _scope;
  late Widget Function(BuildContext context, ChatItem item) _builder;
  bool _isOnline = false;
  List<ChatItem> _items = const [];

  /// The message we are on the way to, or that we just reached.
  MessagePlace? _goal;
  int? _marked;
  Timer? _unmark;

  /// What did not work just now.
  String? _note;
  Timer? _unnote;
  late final StreamSubscription<void> _events;

  Session get _session => widget.session;
  ValueNotifier<ScrollPosition> get _saved => _values.of(
    Setting.scrollPosition,
    server: _session.server,
    chat: _session.fold(widget.chat),
  );

  @override
  void initState() {
    super.initState();
    _refreshScope();
    _session.state.addListener(_onState);
    _settings.addListener(_onSetting);
    _events = _session.events.listen((events) => events.forEach(_onEvent));
    _lifecycle = AppLifecycleListener(onInactive: _savePosition);
    unawaited(_open());
  }

  @override
  void dispose() {
    _savePosition();
    _unmark?.cancel();
    _unnote?.cancel();
    unawaited(_events.cancel());
    _answering.dispose();
    _lifecycle.dispose();
    _session.state.removeListener(_onState);
    _settings.removeListener(_onSetting);
    _history?.reader.dispose();
    _history?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final ScrollPosition(:place, :alignment) = _saved.value;
    final history = ChatHistory(
      _session,
      widget.chat,
      TimelineController(
        position: place == null
            ? const TimelinePosition.latest()
            : TimelinePosition(place.id, alignment),
      ),
    );
    _history = history..addListener(_onHistory);
    (await history.find(place))();
  }

  void _savePosition() {
    final position = _history?.reader.position;
    if (position == null) return;
    final line = _items
        .whereType<ChatLine>()
        .where((line) => line.id == position.id)
        .firstOrNull;
    _saved.value = line == null
        ? ScrollPosition.newest
        : ScrollPosition(line.saved.last.place, position.alignment);
  }

  void _onHistory() => setState(() => _items = _newItems());

  void _onSetting() => setState(() {
    _refreshScope();
    _items = _newItems();
  });

  /// This draws every row again.
  void _refreshScope() {
    final scope = _scope = _newScope();
    final isOnline = _isOnline = _session.state.value.phase == .registered;
    _builder = (context, item) => switch (item) {
      ChatLine() => ChatRow(item, scope: scope),
      ChatGap() => GapRow(
        item,
        isOnline: isOnline,
        fill: () => _history!.fill(item.fillable!),
      ),
    };
  }

  void _onState() {
    final ClientState(:me, :can, :phase) = _session.state.value;
    final isSame =
        _isOnline == (phase == .registered) &&
        me.nick == _scope.me &&
        can.reply == _scope.can.reply &&
        can.react == _scope.can.react &&
        can.unreact == _scope.can.unreact &&
        can.delete == _scope.can.delete;
    if (!isSame) setState(_refreshScope);
  }

  List<ChatItem> _newItems() {
    final history = _history!;
    return itemsOf(
      history.windows,
      fold: _session.fold,
      shows: _shows,
      sends: [
        for (final send in history.sends)
          if (_isShown(send)) send,
      ],
      messageOf: _messageOf,
      marked: _marked,
    );
  }

  bool _shows(MessageKind kind) {
    bool isOn(Setting<bool> setting) =>
        _values.of(Setting.showEvents).value && _values.of(setting).value;
    return switch (kind) {
      MessageKindPrivmsg() || MessageKindNotice() || MessageKindCtcp() => true,
      MessageKindJoin() || MessageKindPart() => isOn(Setting.showJoinsParts),
      MessageKindQuit() => isOn(Setting.showQuits),
      MessageKindKick() => isOn(Setting.showKicks),
      MessageKindNick() => isOn(Setting.showNickChanges),
      MessageKindTopic() || MessageKindMode() => isOn(Setting.showEvents),
    };
  }

  /// The text of a message we held back is in the field again.
  static bool _isShown(PendingSend send) => switch (failureOf(send)) {
    SendFailureWithheld(:final reason) => reason == .unconfirmed,
    _ => true,
  };

  /// Looks like what the server will send back.
  ChatMessage _messageOf(PendingSend send) {
    final LocalUser(:nick, :account) = _session.state.value.me;
    final CommandSend(:target, :text, :kind, :replyTo, :context) =
        send.command as CommandSend;
    return ChatMessage(
      key: MessageKey(timeMs: send.timeMs, seq: 0),
      sender: nick,
      account: account,
      kind: switch (kind) {
        null || SendKind.message => const MessageKindPrivmsg(),
        SendKind.notice => const MessageKindNotice(),
        SendKind.action => const MessageKindCtcp(command: 'ACTION'),
      },
      text: text,
      recipient: context == null ? null : target,
      context: context,
      mentionsMe: false,
      tags: const {},
      historical: false,
      own: true,
      replyTo: replyTo,
      reactions: const {},
    );
  }

  ChatScope _newScope() {
    final ClientState(:me, :can) = _session.state.value;
    final marksMentions = _values.of(Setting.highlightMentions).value;
    return ChatScope(
      target: widget.chat,
      me: me.nick,
      can: can,
      send: _session.send,
      sendAgain: (send) => unawaited(_history!.sendAgain(send)),
      forgetSend: (send) => unawaited(_history!.forgetSend(send)),
      onReply: (message) => _answering.value = message,
      recentEmoji: _values.of(Setting.recentEmojis),
      emojiTone: _values.of(Setting.emojiTone),
      fold: _session.fold,
      personOf: _session.personOf,
      parser: MessageParser(
        linkLabel: ChatLink.labelOf,
        readsMarkdown: _values.of(Setting.renderMarkdown).value,
        fold: _session.fold,
        names: [
          if (marksMentions) ...[
            me.nick,
            ..._values.of(Setting.mentionWords).value,
          ],
        ],
      ),
      avatars: widget.avatars,
      onReplyTo: (msgid) => unawaited(_goTo(msgid)),
      onPerson: widget.onPerson,
      onIrcLink: widget.onIrcLink,
      previewImages: widget.previewImages,
      emoji: widget.emoji,
      pictures: widget.pictures,
      channelAction: widget.channelAction,
      marksMentions: marksMentions,
      swipesToReply: _values.of(Setting.swipeToReply).value,
    );
  }

  /// Says why a reaction or a deletion did not work.
  void _onEvent(ObbyEvent event) {
    final l10n = L10n.of(context);
    switch (event) {
      case ObbyEventCommandRefused(
        command: 'add_reaction' || 'remove_reaction',
      ):
        _tell(l10n.chatReactionRefused);
      case ObbyEventCommandRefused(command: 'redact_message'):
        _tell(l10n.chatNotDeleted);
      case ObbyEventServerReply(
        severity: .fail,
        command: 'REDACT',
        :final text,
      ):
        _tell(l10n.chatNotDeletedBecause('\u2068${shownName(text)}\u2069'));
      default:
    }
  }

  void _tell(String? note) {
    setState(() => _note = note);
    _unnote?.cancel();
    if (note != null) {
      _unnote = Timer(const Duration(seconds: 6), () => _tell(null));
    }
  }

  Future<void> _goTo(String msgid) async {
    final history = _history!;
    final place = await history.locate(msgid);
    if (!mounted) return;
    if (place == null) return _tell(L10n.of(context).chatMessageNotFound);
    _goal = place;
    if (!await history.reader.jumpTo(place.id) || !mounted) return;
    _mark(place.id);
    _unmark?.cancel();
    _unmark = Timer(ChatLine.markStays, () => _mark(null));
  }

  void _mark(int? id) {
    _marked = id;
    _onHistory();
  }

  Future<VoidCallback?> _loadAround(TimelineTarget target) async =>
      switch (target) {
        TimelineLatestTarget() => await _history!.find(null),
        TimelineTimeTarget(:final time) => await _history!.find((
          timeMs: time.millisecondsSinceEpoch,
          id: 0,
        )),
        TimelineItemTarget(:final id) when id == _goal?.id =>
          await _history!.find(_goal),
        TimelineItemTarget() => null,
      };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        Expanded(child: _buildMessages(context)),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight),
          child: Composer(
            session: _session,
            chat: widget.chat,
            answering: _answering,
            quote: _buildAnswered,
            onOpen: widget.onOpen,
          ),
        ),
      ],
    ),
  );

  Widget _buildAnswered(ChatMessage message) => ReplyQuote(
    message,
    _scope,
    onTap: () => unawaited(_goTo(message.msgid!)),
  );

  Widget _buildMessages(BuildContext context) {
    final history = _history;
    if (history == null || !history.isOpen) return const SizedBox.expand();
    final timeline = Timeline<ChatItem>(
      controller: history.reader,
      items: _items,
      idOf: (item) => item.id,
      timeOf: (item) => item.time,
      itemBuilder: _builder,
      loadOlder: history.start == null ? history.loadOlder : null,
      loadNewer: history.isAtEnd ? null : history.loadNewer,
      loadAround: _loadAround,
      start: _buildStart(context, history.start),
      jumpButtons: TimelineJumpButtons(
        onLatest: () => unawaited(history.reader.jumpToLatest()),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(child: timeline),
        if (_note case final note?)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ActionStrip(note, onDismiss: () => _tell(null)),
          ),
      ],
    );
  }

  Widget? _buildStart(BuildContext context, HistoryStart? start) {
    final l10n = L10n.of(context);
    if (start == null) return null;
    final text = Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        switch (start) {
          HistoryStart.beginning => l10n.chatBeginning(
            '\u2068${shownName(widget.chat)}\u2069',
          ),
          HistoryStart.unavailable => l10n.chatNothingOlder,
          HistoryStart.offline => l10n.chatOlderOffline,
        },
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
    return start == .offline ? AfterWait(child: text) : text;
  }
}
