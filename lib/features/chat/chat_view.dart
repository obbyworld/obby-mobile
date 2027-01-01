import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide ScrollPosition;
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/live_value.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/chat_history.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/composer/composer.dart';
import 'package:obby_mobile/features/chat/gap_row.dart';
import 'package:obby_mobile/features/chat/read_state.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/features/chat/server_notice.dart';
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
import 'package:obby_mobile/ui/timeline/timeline_range.dart';
import 'package:provider/provider.dart';

/// What was said in one chat. Give it a key of the server and the chat.
class ChatView extends StatefulWidget {
  const new({
    required this.session,
    required this.chat,
    required this.avatars,
    required this.onPerson,
    required this.onLogin,
    required this.onSound,
    required this.onIrcLink,
    required this.onOpen,
    required this.goal,
    required this.line,
    required this.onShowNotices,
    this.unread,
    this.notices,
    this.previewImages,
    this.emoji,
    this.media,
    this.loaderOf,
    this.fileActions,
    this.thumbnail,
    this.mediaChanges,
    this.onClosed,
    this.channelAction,
    this.lock,
    super.key,
  });

  final Session session;

  /// The channel or the person, as the server spells it.
  final String chat;

  final AvatarBuilder avatars;
  final ValueChanged<String> onPerson;
  final VoidCallback onLogin;

  /// The composer records or plays a sound, so nothing else may.
  final VoidCallback onSound;
  final ValueChanged<ServerLink> onIrcLink;

  /// What the server said to us alone.
  final ValueListenable<List<ServerNotice>>? notices;
  final VoidCallback onShowNotices;

  /// What waits in each chat of this server.
  final ValueListenable<Map<CaseFolded, ({int unread, int mentions})>>? unread;

  /// The message to go to. We take it away as soon as we are on our way.
  final ValueNotifier<SearchHit?> goal;

  /// What to write in a chat, for the reader to send. The composer clears it.
  final ValueNotifier<({String chat, String text})?> line;

  /// Opens another chat of the same server.
  final ValueChanged<String> onOpen;
  final PictureBuilder? previewImages;
  final PictureBuilder? emoji;
  final MediaBuilder? media;
  final VoidCallback? Function(String address)? loaderOf;
  final FileActions? fileActions;
  final ThumbnailBuilder? thumbnail;

  /// Tells when any of these builders gives something else.
  final Listenable? mediaChanges;
  final VoidCallback? onClosed;
  final VoidCallback? Function(String channel)? channelAction;

  /// See [Composer.lock].
  final Widget? lock;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  /// Where the "New" line goes, as a part of the height.
  static const _lineAt = 0.08;

  /// Where the "New" line stood when we last looked.
  MessagePlace? _line;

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
    _values.of(Setting.ignoreList),
    _values.of(Setting.renderMarkdown),
    _values.of(Setting.swipeToReply),
    ?widget.mediaChanges,
  ]);
  ChatHistory? _history;
  late final ReadState _read = ReadState(
    _session,
    widget.chat,
    _session.timelineOf(widget.chat),
  );
  bool _isOnScreen = true;
  late bool _hasFocus =
      (WidgetsBinding.instance.lifecycleState ?? .resumed) == .resumed;
  late ChatScope _scope;
  late Widget Function(BuildContext context, ChatItem item) _builder;
  bool _isOnline = false;
  List<ChatItem> _items = const [];
  final _messages = ValueNotifier<List<ChatMessage>>(const []);

  late final LiveValue<List<DayCount>> _days = LiveValue(
    const [],
    _session.timelineOf(widget.chat).days,
  )..addListener(_onDays);
  TimelineRange? _range;

  /// The message we are on the way to, or that we just reached.
  MessagePlace? _goal;
  int? _marked;
  Timer? _unmark;

  /// What did not work just now.
  String? _note;
  VoidCallback? _onNote;
  int? _answer;

  /// Servers also send such lines without a question.
  final _sinceAsked = Stopwatch();
  static const _answerTime = Duration(seconds: 30);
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
    _lifecycle = AppLifecycleListener(
      onInactive: _savePosition,
      onStateChange: _onLifecycle,
    );
    _answer = widget.notices?.value.lastOrNull?.id;
    widget.notices?.addListener(_onNotice);
    widget.goal.addListener(_goToGoal);
    unawaited(_open());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isOnScreen = TickerMode.valuesOf(context).enabled;
    _followReader();
  }

  @override
  void dispose() {
    _savePosition();
    widget.notices?.removeListener(_onNotice);
    widget.goal.removeListener(_goToGoal);
    _read.dispose();
    _days.dispose();
    _unmark?.cancel();
    _unnote?.cancel();
    unawaited(_events.cancel());
    _answering.dispose();
    _lifecycle.dispose();
    _session.state.removeListener(_onState);
    _settings.removeListener(_onSetting);
    _history?.reader.dispose();
    _history?.dispose();
    _messages.dispose();
    widget.onClosed?.call();
    super.dispose();
  }

  Future<void> _open() async {
    final ScrollPosition(place: savedPlace, :alignment) = _saved.value;
    await _read.refresh();
    if (!mounted) return;
    final line = _line = _read.firstUnread;
    final place = savedPlace ?? line;
    final history = ChatHistory(
      _session,
      widget.chat,
      TimelineController(
        position: place == null
            ? const TimelinePosition.latest()
            : TimelinePosition(
                place.id,
                savedPlace == null ? _lineAt : alignment,
              ),
      ),
    );
    _history = history..addListener(_onHistory);
    history.reader.addListener(_followReader);
    _read.addListener(_onLine);
    (await history.find(place))();
    _goToGoal();
  }

  void _onLifecycle(AppLifecycleState state) {
    _hasFocus = state == .resumed;
    _followReader();
  }

  void _onLine() {
    setState(() {});
    final before = _line;
    final line = _line = _read.firstUnread;
    final reader = _history!.reader;
    // The server can send the older part of what is new after the newer one.
    if (line != null &&
        before != null &&
        line.timeMs < before.timeMs &&
        reader.intent == .holding &&
        reader.position.id == before.id) {
      unawaited(reader.jumpTo(line.id, alignment: _lineAt));
    }
    _followReader();
  }

  /// Decides from what is on screen now whether the reader sees what comes.
  void _followReader() {
    final history = _history;
    if (history == null || !history.isOpen) return;
    final TimelineController(:intent, :position, :visible) = history.reader;
    if (visible == null) return;
    final line = _read.firstUnread;
    final isLooking = _isOnScreen && _hasFocus;
    if (line != null && history.isAtEnd) {
      if (intent == .following &&
          (!isLooking || _read.hasMissed) &&
          _isAbove(line, visible.first)) {
        _read.takeBack();
        unawaited(history.reader.jumpTo(line.id, alignment: _lineAt));
        return;
      }
      // What is new takes less than the screen, so this is the end.
      if (intent == .holding &&
          position.id == line.id &&
          position.alignment > _lineAt + 0.01 &&
          visible.last == _items.last.id) {
        unawaited(history.reader.jumpToLatest());
        return;
      }
    }
    _read.update(
      isLooking: isLooking,
      isAtEnd: history.isAtEnd && intent == .following,
      newestMs: history.windows.last.messages.lastOrNull?.message.key.timeMs,
    );
  }

  /// Whether [line] is above the first item on screen.
  bool _isAbove(MessagePlace line, Object firstShown) {
    if (firstShown == line.id) return false;
    for (final item in _items) {
      if (item.id == line.id) return true;
      if (item.id == firstShown) return false;
    }
    return false;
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

  void _onHistory() {
    setState(() {
      _refreshItems();
      _refreshRange();
    });
    _followReader();
    if (_items.isNotEmpty &&
        !(_isOnKnownDay(_items.first) && _isOnKnownDay(_items.last))) {
      _days.markStale();
    }
  }

  bool _isOnKnownDay(ChatItem item) {
    final days = _days.value;
    if (days.isEmpty) return false;
    final last = days.last.day;
    return !item.time.isBefore(days.first.day) &&
        item.time.isBefore(DateTime(last.year, last.month, last.day + 1));
  }

  void _onDays() => setState(_refreshRange);

  /// Messages come in after the days were counted, and the range ends with the
  /// newest one.
  void _refreshRange() {
    final days = _days.value;
    if (days.isEmpty) return _range = null;
    final newest = _items.lastOrNull?.time.millisecondsSinceEpoch ?? 0;
    _range = TimelineRange([
      for (final (day: _, :messages, :firstMs, :lastMs) in days)
        (
          start: DateTime.fromMillisecondsSinceEpoch(firstMs),
          end: DateTime.fromMillisecondsSinceEpoch(
            lastMs == days.last.lastMs ? max(lastMs, newest) : lastMs,
          ),
          weight: messages,
        ),
    ]);
  }

  void _onSetting() => setState(() {
    _refreshScope();
    if (_history != null) _refreshItems();
  });

  void _refreshItems() {
    _items = _newItems();
    _messages.value = [
      for (final item in _items)
        if (item is ChatLine) item.message,
    ];
  }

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
      hides: _hides(),
      sends: history.sends,
      messageOf: _messageOf,
      marked: _marked,
    );
  }

  bool Function(ChatMessage message) _hides() {
    bool isOff(Setting<bool> setting) =>
        !_values.of(Setting.showEvents).value || !_values.of(setting).value;
    return (message) =>
        !message.own &&
            _session.isIgnored(
              message.sender,
              username: message.username,
              host: message.host,
            ) ||
        switch (message.kind) {
          MessageKindPrivmsg() ||
          MessageKindNotice() ||
          MessageKindCtcp() => false,
          MessageKindJoin() ||
          MessageKindPart() => isOff(Setting.showJoinsParts),
          MessageKindQuit() => isOff(Setting.showQuits),
          MessageKindKick() => isOff(Setting.showKicks),
          MessageKindNick() => isOff(Setting.showNickChanges),
          MessageKindTopic() || MessageKindMode() => isOff(Setting.showEvents),
        };
  }

  /// Looks like what the server will send back.
  ChatMessage _messageOf(PendingSend send) {
    final LocalUser(:nick, :account) = _session.state.value.me;
    final CommandSend(:target, :text, :kind, :replyTo, :context, :file) =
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
      ignored: false,
      tags: const {},
      historical: false,
      own: true,
      pushed: false,
      replyTo: replyTo,
      reactions: const {},
      // Its links then stay as private as those of a message that arrived.
      encryption: file != null
          ? MessageEncryptionFile(file: file)
          : send.isPrivate
          ? const MessageEncryptionEncrypted()
          : null,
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
      sendAgain: (send, {required mayBePlain}) =>
          unawaited(_history!.sendAgain(send, mayBePlain: mayBePlain)),
      forgetSend: (send) => unawaited(_history!.forgetSend(send)),
      onReply: (message) => _answering.value = message,
      recentEmoji: _values.of(Setting.recentEmojis),
      emojiTone: _values.of(Setting.emojiTone),
      fold: _session.fold,
      personOf: _session.personOf,
      targetOf: _session.targetOf,
      keys: _session.keys,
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
        mentions: _session.mentions,
      ),
      ignores: _session.ignores,
      hostsOf: _session.hostsOf,
      avatars: widget.avatars,
      onReplyTo: (msgid) => unawaited(_goTo(msgid)),
      onPerson: widget.onPerson,
      onIrcLink: widget.onIrcLink,
      previewImages: widget.previewImages,
      emoji: widget.emoji,
      media: widget.media,
      loaderOf: widget.loaderOf,
      fileActions: widget.fileActions,
      thumbnail: widget.thumbnail,
      messages: _messages,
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

  void _onNotice() {
    final notice = widget.notices!.value.lastOrNull;
    if (notice == null || notice.kind != .answer || notice.id == _answer) {
      return;
    }
    if (!_sinceAsked.isRunning || _sinceAsked.elapsed > _answerTime) return;
    _answer = notice.id;
    // Its first line stands for all of them.
    _tell(shownName(notice.text), onTap: widget.onShowNotices);
  }

  void _tell(String? note, {VoidCallback? onTap}) {
    setState(() {
      _note = note;
      _onNote = onTap;
    });
    _unnote?.cancel();
    if (note != null) {
      _unnote = Timer(const Duration(seconds: 6), () => _tell(null));
    }
  }

  /// The timeline is there one frame after the first messages.
  void _goToGoal() => WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (!mounted || !(_history?.isOpen ?? false)) return;
      final goal = widget.goal.value;
      if (goal == null || goal.chat != _session.keyOf(widget.chat)) return;
      widget.goal.value = null;
      final message = goal.message.message;
      unawaited(switch (message.msgid) {
        final msgid? => _goTo(msgid),
        null => _history!.reader.jumpToTime(timeOf(message)),
      });
    })
    ..ensureVisualUpdate();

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
        TimelineItemTarget(:final id) => switch ([
          _goal,
          _read.firstUnread,
        ].nonNulls.where((place) => place.id == id).firstOrNull) {
          final place? => await _history!.find(place),
          null => null,
        },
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
            line: widget.line,
            quote: _buildAnswered,
            onOpen: widget.onOpen,
            onPerson: widget.onPerson,
            lock: widget.lock,
            onAsk: () => _sinceAsked
              ..reset()
              ..start(),
            onLogin: widget.onLogin,
            onSound: widget.onSound,
          ),
        ),
      ],
    ),
  );

  Widget _buildAnswered(ChatMessage message) => ReplyQuote(
    message,
    _scope,
    onTap: () {
      if (message.msgid case final msgid?) unawaited(_goTo(msgid));
    },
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
      range: _range,
      unreadId: _read.firstUnread?.id,
      start: _buildStart(context, history.start),
      jumpButtons: _buildJumpButtons(history.reader),
    );
    return Stack(
      children: [
        Positioned.fill(child: timeline),
        if (_note case final note?)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ActionStrip(
              note,
              action: _onNote == null ? null : L10n.of(context).chatShowAnswer,
              onAction: _onNote,
              onDismiss: () => _tell(null),
            ),
          ),
      ],
    );
  }

  Widget _buildJumpButtons(TimelineController reader) {
    void onLatest() => unawaited(reader.jumpToLatest());
    final unread = widget.unread;
    if (unread == null) return TimelineJumpButtons(onLatest: onLatest);
    return ValueListenableBuilder(
      valueListenable: unread,
      builder: (context, chats, _) {
        final waiting = chats[_session.fold(widget.chat)];
        return TimelineJumpButtons(
          onLatest: onLatest,
          unread: waiting?.unread ?? 0,
          mentions: waiting?.mentions ?? 0,
          onNextMention: _goToMention,
        );
      },
    );
  }

  void _goToMention() {
    final reader = _history!.reader;
    final last = reader.visible?.last;
    final next = _items
        .skipWhile((item) => item.id != last)
        .skip(1)
        .whereType<ChatLine>()
        .where((line) => line.message.mentionsMe)
        .firstOrNull;
    unawaited(next == null ? reader.jumpToLatest() : reader.jumpTo(next.id));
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
