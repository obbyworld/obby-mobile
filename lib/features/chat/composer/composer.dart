import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/bot_call.dart';
import 'package:obby_mobile/features/chat/composer/bot_form.dart';
import 'package:obby_mobile/features/chat/composer/completion.dart';
import 'package:obby_mobile/features/chat/composer/enter_key.dart';
import 'package:obby_mobile/features/chat/composer/format_sheet.dart';
import 'package:obby_mobile/features/chat/composer/refusal.dart';
import 'package:obby_mobile/features/chat/composer/sent_texts.dart';
import 'package:obby_mobile/features/chat/composer/styled_text.dart';
import 'package:obby_mobile/features/chat/composer/suggestion_list.dart';
import 'package:obby_mobile/features/chat/composer/typed_command.dart';
import 'package:obby_mobile/features/chat/composer/typing_notices.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_picker.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// Where the reader writes. It stays inside the height it gets.
class Composer extends StatefulWidget {
  const new({
    required this.session,
    required this.chat,
    required this.answering,
    required this.quote,
    required this.onOpen,
    super.key,
  });

  final Session session;

  /// The channel or the person, as the server spells it.
  final String chat;

  /// The message being replied to. The composer clears it.
  final ValueNotifier<ChatMessage?> answering;

  /// Shows the message being replied to.
  final Widget Function(ChatMessage message) quote;

  /// Opens another chat, which a command led to.
  final ValueChanged<String> onOpen;

  @override
  State<Composer> createState() => _ComposerState();
}

/// What was said here is in the timeline, also when it failed. A command can
/// say something in another chat, which then opens.
typedef _Sent = ({
  String text,
  ChatMessage? answering,
  bool isHere,
  String? opens,
});

class _ComposerState extends State<Composer> {
  static const _writingPause = Duration(seconds: 1);
  static const _answerTime = Duration(seconds: 10);

  /// The part of the height that the text may take on a phone on its side.
  static const double _mostForText = 2 / 3;
  static const double _textPadding = 13;

  late final ValueStore _values = context.read();
  late final Drafts _drafts = context.read();
  late final StreamSubscription<ObbyEvent> _events;
  late final AppLifecycleListener _lifecycle;
  StyledText _text = StyledText();
  late final FocusNode _focus = FocusNode(onKeyEvent: _onKey);
  late final TypingNotices _typing = TypingNotices(_sayTyping);
  late final Completion _completion = Completion(
    _session,
    _values,
    _text,
    chat: _chat,
    texts: () => L10n.of(context),
  );

  /// What we sent, until the engine says how that ended.
  final Map<int, _Sent> _sent = {};

  /// Which of the sent texts is in the field.
  int? _recalled;

  /// The last command, while an answer to it can come.
  String? _ran;
  Timer? _ranLongAgo;

  /// The bot command that the reader fills in instead of the field.
  BotCall? _call;

  /// The name of one that the reader left, whose words stay in the field.
  String? _leftCall;

  /// The last one that ran, while an answer to it can come.
  BotCall? _ranCall;

  /// The channel that we open once we are in it.
  CaseFolded? _joining;

  /// It changes when the channel or the person gets a new name.
  late String _chat = widget.chat;
  Timer? _draftSoon;

  /// The message that the draft replies to, until we have read it.
  String? _repliesTo;

  /// The last answer to whether a text of this chat may reach the disk.
  bool _isKept = false;
  TextDirection? _direction;

  /// Why the last text came back, until the reader goes on.
  String? _notice;

  /// Whether the reader wanted to send while the chat takes no messages.
  bool _isHeld = false;

  Session get _session => widget.session;

  late final Listenable _whatWeMaySend = Listenable.merge([
    _session.state,
    _session.targets,
  ]);

  @override
  void initState() {
    super.initState();
    final draft = _drafts.read(_session.server, _session.fold(_chat));
    _text.readRaw(draft.text);
    _direction = directionOfText(_text.text);
    _text.addListener(_followDirection);
    widget.answering.addListener(_onAnswering);
    if (draft.replyTo case final msgid?) unawaited(_readAnswered(msgid));
    _events = _session.events.expand((events) => events).listen(_onEvent);
    _lifecycle = AppLifecycleListener(onInactive: _keepDraft);
    _values.of(Setting.keepHistory).addListener(_onKeepingChanged);
    unawaited(_storeAsAllowed());
  }

  @override
  void dispose() {
    _draftSoon?.cancel();
    // A session that has ended would say that nothing may be kept.
    _store(_session.fold(_chat), _draft);
    _forgetCommand();
    _call?.dispose();
    _typing.dispose();
    _lifecycle.dispose();
    _values.of(Setting.keepHistory).removeListener(_onKeepingChanged);
    unawaited(_events.cancel());
    widget.answering.removeListener(_onAnswering);
    _completion.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onEvent(ObbyEvent event) {
    if (event case ObbyEventSendConfirmed(:final id)) {
      final sent = _sent.remove(id);
      if (sent == null || sent.isHere) return;
      _forgetCommand();
      if (sent.opens case final chat?) _open(chat);
    } else if (event case ObbyEventSendFailed(:final id, :final reason)) {
      if (_sent.remove(id) case final sent?) _onFailed(sent, reason);
    } else if (event
        case ObbyEventModelChanged(
          change: ModelChangeNickChanged(:final from, :final to) ||
              ModelChangeChannelRenamed(:final from, :final to),
        )
        when _session.fold(from) == _session.fold(_chat)) {
      _follow(to);
    } else if (event case ObbyEventEncryptionChanged(:final nick)
        when _session.fold(nick) == _session.fold(_chat)) {
      _onKeepingChanged();
    } else if (event
        case ObbyEventModelChanged(
          change: ModelChangeChannelJoined(:final channel),
        )
        when _session.fold(channel) == _joining) {
      _joining = null;
      _open(channel);
    } else if (event
        case ObbyEventCommandRefused(command: 'run_bot_command', :final reason)
        when _ranCall != null) {
      _onCallRefused(reason);
    } else if (_ran case final line?) {
      final notice = refusalOf(event, line, L10n.of(context));
      if (notice == null) return;
      _forgetCommand();
      // A password does not come back on the screen, and a command does not mix
      // with what was typed since.
      final isDropped = canHoldSecret(line) || _text.text.isNotEmpty;
      _takeBack(isDropped ? '' : line, null, notice);
    }
  }

  void _onCallRefused(Refusal reason) {
    final call = _ranCall!;
    final comesBack = _call == null && _text.text.isEmpty;
    if (comesBack) _ranCall = null;
    _forgetCommand();
    setState(() {
      if (comesBack) _call = call;
      if (reason case RefusalBotOption(:final option, :final problem)
          when comesBack && call.fields.containsKey(option)) {
        call.problems[option] = problem;
      } else {
        _notice = reasonOf(reason, L10n.of(context));
      }
    });
    _keepDraft();
  }

  void _onFailed(_Sent sent, SendFailure reason) {
    if (!sent.isHere) _forgetCommand();
    final texts = L10n.of(context);
    final notice = switch (reason) {
      SendFailureWithheld(:final reason) => _noticeOf(reason),
      _ when sent.isHere => null,
      SendFailureRefused(:final text) => shownName(text),
      SendFailureMissingCapability() => texts.composerNotOffered,
      SendFailureInvalid() => texts.composerInvalid,
      SendFailureUnanswered() => texts.composerUnanswered,
      SendFailureDisconnected() => texts.composerNotConnected,
    };
    if (notice != null) _takeBack(sent.text, sent.answering, notice);
  }

  /// Whoever writes already stays here.
  void _open(String chat) {
    if (_text.text.isEmpty) widget.onOpen(chat);
  }

  void _forgetCommand() {
    _ranLongAgo?.cancel();
    _ran = null;
    _ranCall?.dispose();
    _ranCall = null;
    _joining = null;
  }

  /// Null when the message may have arrived, so the reader has to decide on it
  /// in the chat.
  String? _noticeOf(WithheldReason reason) {
    final texts = L10n.of(context);
    return switch (reason) {
      .notReady => texts.composerWithheldNotReady,
      .keyChanged => texts.composerWithheldKeyChanged,
      .keysUnavailable => texts.composerWithheldKeysUnavailable,
      .tooLong || .notEncryptable => texts.composerWithheldNotEncryptable,
      .unconfirmed => null,
    };
  }

  void _takeBack(String text, ChatMessage? answering, String notice) {
    if (text.isNotEmpty) {
      _text.readRaw([text, if (_text.text.isNotEmpty) _raw].join('\n'));
    }
    widget.answering.value ??= answering;
    setState(() => _notice = notice);
    _keepDraft();
  }

  void _follow(String newName) {
    _saveDraft(const Draft());
    setState(() => _chat = _completion.chat = newName);
    _keepDraft();
  }

  /// The text with the codes of its styles, as it is sent, kept and recalled.
  String get _raw => _text.raw(plainUntil: TypedCommand.endOfName(_text.text));

  void _followDirection() {
    final direction = directionOfText(_text.text);
    if (direction != _direction) setState(() => _direction = direction);
  }

  void _onAnswering() {
    final msgid = widget.answering.value?.msgid;
    // A chat that opens with a draft leaves the keyboard closed.
    if (msgid != null && msgid != _repliesTo) _focus.requestFocus();
    _repliesTo = null;
  }

  Future<void> _readAnswered(String msgid) async {
    _repliesTo = msgid;
    final timeline = _session.timelineOf(_chat);
    final place = await timeline.placeOf(msgid);
    final window = place == null
        ? null
        : await timeline.around(place, limit: 2);
    if (!mounted || _repliesTo != msgid) return;
    widget.answering.value = window?.messages
        .map((it) => it.message)
        .firstWhereOrNull((it) => it.msgid == msgid);
    _repliesTo = null;
  }

  void _onChanged(String text) {
    final command = TypedCommand.read(text);
    final offered =
        command == null || TypedCommand.endOfName(text) == text.length
        ? null
        : _completion.offered(command.name);
    if (offered == null) {
      _leftCall = null;
    } else if (offered.command.options.isNotEmpty &&
        offered.typed != _leftCall) {
      return _startCall(offered, command!);
    }
    _onTyped(text);
  }

  void _onTyped(String text) {
    _draftSoon?.cancel();
    _draftSoon = Timer(_writingPause, _keepDraft);
    _isMessage(text) ? _typing.type() : _typing.end();
    if (_notice != null || _isHeld) _dropNotice();
  }

  void _dropNotice() => setState(() {
    _notice = null;
    _isHeld = false;
  });

  static bool _isMessage(String text) =>
      text.trim().isNotEmpty && TypedCommand.read(text) == null;

  static bool _canSend(String text) =>
      _isMessage(text) || (TypedCommand.read(text)?.name.isNotEmpty ?? false);

  void _sayTyping(TypingState state) {
    if (_problem == null && _values.of(Setting.sendTyping).value) {
      _session.send(CommandSetTyping(target: _chat, state: state));
    }
  }

  bool get _isConnected => _session.state.value.phase == .registered;

  /// Why the chat takes no messages now, or null when it does.
  String? get _problem {
    final texts = L10n.of(context);
    if (!_isConnected) return texts.composerNotConnected;
    final key = _session.fold(_chat);
    final isIn =
        !_isChannel(_chat) ||
        _session.targets.value.any(
          (it) => it.memberCount > 0 && _session.fold(it.name) == key,
        );
    if (!isIn) return texts.composerNotInChannel;
    final mayWrite = _session.targets.value.every(
      (it) => it.mayWrite || _session.fold(it.name) != key,
    );
    return mayWrite ? null : texts.composerNotWritable;
  }

  bool _isChannel(String name) => _values
      .of(Setting.channelPrefixes, server: _session.server)
      .value
      .split('')
      .any(name.startsWith);

  Draft get _draft => Draft(
    text: _call?.line ?? _raw,
    replyTo: widget.answering.value?.msgid ?? _repliesTo,
  );

  void _keepDraft() {
    _draftSoon?.cancel();
    _saveDraft(_draft);
  }

  void _saveDraft(Draft draft) {
    _store(_session.fold(_chat), draft);
    unawaited(_storeAsAllowed());
  }

  /// The draft leaves the disk at once, and returns when it may.
  void _onKeepingChanged() {
    _isKept = false;
    _keepDraft();
  }

  /// The answer can come when another composer has the chat, so we store the
  /// draft as it is by then.
  Future<void> _storeAsAllowed() async {
    final chat = _session.fold(_chat);
    _isKept = await _session.isKept(_chat);
    _store(chat, _drafts.read(_session.server, chat));
  }

  void _store(CaseFolded chat, Draft draft) => _drafts.write(
    _session.server,
    chat,
    draft,
    isKept:
        _isKept &&
        TypedCommand.read(draft.text) == null &&
        !canHoldSecret(draft.text),
  );

  /// Takes the [command] out of the field, and asks for what the bot needs.
  void _startCall(OfferedCommand offered, TypedCommand command) {
    final call = BotCall(offered, rest: withoutCodes(command.rest));
    _text.clear();
    if (call.takesPassword) _forgetTyped();
    _completion.close();
    _typing.end();
    setState(() => _call = call);
    _dropNotice();
  }

  void _runCall() {
    final call = _call!;
    if (!_isConnected) return setState(() => _isHeld = true);
    setState(call.check);
    if (call.problems.isNotEmpty) return call.focus();
    _forgetCommand();
    _session.send(call.toCommand(_chat));
    SentTexts.add(_session, _chat, call.line);
    _ranCall = call;
    _ranLongAgo = Timer(_answerTime, _forgetCommand);
    _leaveCall();
  }

  void _cancelCall() {
    final call = _call!;
    _leftCall = call.offered.typed;
    _text.readRaw(call.line);
    _leaveCall();
    WidgetsBinding.instance.addPostFrameCallback((_) => call.dispose());
  }

  void _leaveCall() {
    setState(() => _call = null);
    _dropNotice();
    _keepDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  /// The field remembers what was typed to undo it, until it gets another
  /// controller. The keyboard writes to the old one until the next frame.
  void _forgetTyped() {
    final before = _text;
    final text = StyledText()
      ..value = before.value
      ..addListener(_followDirection);
    before
      ..removeListener(_followDirection)
      ..addListener(() => text.value = before.value);
    _completion.follow(text);
    setState(() => _text = text);
    WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
  }

  void _send() {
    final text = _raw;
    if (!_canSend(_text.text)) return;
    final command = TypedCommand.read(text);
    final offered = command == null ? null : _completion.offered(command.name);
    if (offered != null && offered.command.options.isNotEmpty) {
      return _startCall(offered, command!);
    }
    final (:commands, :missing) = offered != null
        ? (commands: [BotCall(offered).toCommand(_chat)], missing: null)
        : command?.resolve(chat: _chat, isChannel: _isChannel, say: _say) ??
              (commands: [_say(text, .message)], missing: null);
    if (missing != null) {
      setState(() => _notice = _noticeOfMissing(missing, '/${command!.name}'));
      return;
    }
    final saysHere = command == null || command.name == 'me';
    if (_problem != null && (saysHere || !_isConnected)) {
      setState(() => _isHeld = true);
      return;
    }
    if (!saysHere) _awaitAnswer(text, commands);
    for (final command in commands) {
      if (command is CommandSend) {
        _sent[command.id] = (
          text: text,
          answering: saysHere ? widget.answering.value : null,
          isHere: saysHere,
          opens: saysHere || command.context != null ? null : command.target,
        );
      }
      _session.send(command);
    }
    if (saysHere) {
      widget.answering.value = null;
      if (_session.state.value.me.away != null) {
        _session.send(const CommandSetAway());
      }
    }
    SentTexts.add(_session, _chat, text);
    _text.clear();
    if (canHoldSecret(text)) _forgetTyped();
    _typing.end();
    _dropNotice();
    _keepDraft();
  }

  /// Who reads what we say. An answer to a message that only some people read
  /// goes to the same people.
  String get _readers => switch (widget.answering.value) {
    ChatMessage(context: != null, own: false, :final sender) => sender,
    final message => message?.recipient ?? _chat,
  };

  CommandSend _say(String text, SendKind kind) => CommandSend(
    id: Session.newId(),
    target: _readers,
    text: text,
    kind: kind,
    context: widget.answering.value?.context,
    // The engine refuses a reply that the server cannot carry.
    replyTo: _session.state.value.can.reply
        ? widget.answering.value?.msgid
        : null,
  );

  void _awaitAnswer(String text, List<Command> commands) {
    _forgetCommand();
    _ran = text;
    _ranLongAgo = Timer(_answerTime, _forgetCommand);
    if (commands case [CommandJoin(:final channel), ...]) {
      _joining = _session.fold(channel);
    }
  }

  String _noticeOfMissing(Missing missing, String command) {
    final texts = L10n.of(context);
    return switch (missing) {
      .channel => texts.composerAddChannel(command),
      .nick => texts.composerAddNick(command),
      .text => texts.composerAddText(command),
    };
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    if (!_isChoosingCharacters &&
        (_completes(event) || _formats(event) || _recalls(event))) {
      return .handled;
    }
    if (isEnter(event) && !_isChoosingCharacters && _sendsOnEnter) {
      if (event is KeyDownEvent) _send();
      return .handled;
    }
    if (event.logicalKey == .escape && widget.answering.value != null) {
      widget.answering.value = null;
      return .handled;
    }
    return .ignored;
  }

  /// Whether the suggestions take this key.
  bool _completes(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed || keys.isControlPressed || keys.isMetaPressed) {
      return false;
    }
    if (!_completion.isOpen) {
      if (event.logicalKey != .tab || !_completion.completeNick()) return false;
      _onTyped(_text.text);
      return true;
    }
    switch (event.logicalKey) {
      case .arrowUp:
        _completion.choose(_completion.chosen + 1);
      case .arrowDown:
        _completion.choose(_completion.chosen - 1);
      case .escape:
        _completion.close();
      case _ when isEnter(event) || event.logicalKey == .tab:
        _accept(_completion.suggestions[_completion.chosen]);
      case _:
        return false;
    }
    return true;
  }

  bool _formats(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    final isApple = switch (defaultTargetPlatform) {
      .iOS || .macOS => true,
      _ => false,
    };
    final format = switch (event.logicalKey) {
      .keyB => TextFormat.bold,
      .keyI => TextFormat.italic,
      .keyU => TextFormat.underline,
      _ => null,
    };
    if (format == null ||
        keys.isMetaPressed != isApple ||
        keys.isControlPressed == isApple ||
        keys.isShiftPressed ||
        keys.isAltPressed) {
      return false;
    }
    _text.toggle(format);
    _onTyped(_text.text);
    return true;
  }

  Future<void> _formatSelection() async {
    await formatSelection(context, _text);
    if (!mounted) return;
    _focus.requestFocus();
    _onTyped(_text.text);
  }

  Future<void> _addEmoji() async {
    final emoji = await pickEmoji(
      context,
      recent: _values.of(Setting.recentEmojis),
      tone: _values.of(Setting.emojiTone),
    );
    if (!mounted) return;
    _focus.requestFocus();
    if (emoji == null) return;
    final TextEditingValue(:text, :selection) = _text.value;
    _text.value = _text.value.replaced(
      selection.isValid ? selection : TextRange.collapsed(text.length),
      emoji,
    );
    _onTyped(_text.text);
  }

  /// Whether the arrows go through what we sent, from an empty field on.
  bool _recalls(KeyEvent event) {
    final step = switch (event.logicalKey) {
      .arrowUp => 1,
      .arrowDown => -1,
      _ => 0,
    };
    final sent = SentTexts.of(_session, _chat);
    final caret = _text.selection.end;
    final at = switch (_recalled) {
      _ when _text.text.isEmpty => -1,
      final at?
          when _raw == sent.elementAtOrNull(at) && caret == _text.text.length =>
        at,
      _ => null,
    };
    if (step == 0 || at == null || HardwareKeyboard.instance.isShiftPressed) {
      return false;
    }
    final next = at + step;
    if (next < -1 || next >= sent.length) return at >= 0;
    _recalled = next < 0 ? null : next;
    _text.readRaw(next < 0 ? '' : sent[next]);
    _completion.close();
    _onTyped(_text.text);
    return true;
  }

  void _offerSentTexts() {
    _focus.requestFocus();
    _completion.offer(SentTexts.of(_session, _chat));
  }

  void _accept(Suggestion suggestion) {
    if (_text.text.isEmpty) {
      _text.readRaw(suggestion.inserted);
      _completion.close();
      _onTyped(_text.text);
    } else {
      _completion.accept(suggestion);
      _onChanged(_text.text);
    }
  }

  /// Enter then picks the characters. On Android the input method takes that
  /// key before we see it, and underlines words that need no choice.
  bool get _isChoosingCharacters =>
      defaultTargetPlatform != TargetPlatform.android &&
      _text.value.isComposingRangeValid;

  bool get _sendsOnEnter =>
      !_values.of(Setting.multilineInput).value ||
      HardwareKeyboard.instance.isShiftPressed !=
          _values.of(Setting.newLineOnShiftEnter).value;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(12, 4, 12, 12),
    child: SuggestionList(
      completion: _completion,
      focus: _focus,
      onAccept: _accept,
      child: TextFieldTapRegion(
        child: Material(
          color: ObbyColors.of(context).raised,
          borderRadius: BorderRadius.circular(ObbyRadius.panel),
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    reverse: true,
                    child: ListenableBuilder(
                      listenable: _whatWeMaySend,
                      builder: (context, _) => _buildAbove(context),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: max(
                      kMinInteractiveDimension,
                      constraints.maxHeight * _mostForText,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: switch (_call) {
                          null => _buildField(context),
                          final call when call.canBePrivate => _buildPrivacy(
                            call,
                          ),
                          _ => const SizedBox.shrink(),
                        },
                      ),
                      if (_call == null) _buildEmojiButton(context),
                      _buildSendButton(context),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildAbove(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_notice ?? (_isHeld ? _problem : null) case final notice?)
        _buildNotice(context, notice),
      ValueListenableBuilder(
        valueListenable: widget.answering,
        builder: (context, message, _) => message == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
                child: Row(
                  children: [
                    Expanded(child: widget.quote(message)),
                    IconButton(
                      tooltip: L10n.of(context).composerCancelReply,
                      color: ObbyColors.of(context).muted,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => widget.answering.value = null,
                    ),
                  ],
                ),
              ),
      ),
      if (_call case final call?)
        BotForm(
          call,
          session: _session,
          chat: _chat,
          onRun: _runCall,
          onCancel: _cancelCall,
        ),
    ],
  );

  Widget _buildNotice(BuildContext context, String notice) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Semantics(
      liveRegion: true,
      child: Text(
        notice,
        style: Theme.of(context).textTheme.bodySmall!
            .copyWith(color: ObbyColors.of(context).danger),
      ),
    ),
  );

  Widget _buildField(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _whatWeMaySend,
      _values.of(Setting.multilineInput),
      widget.answering,
    ]),
    builder: (context, _) => TextField(
      controller: _text,
      focusNode: _focus,
      minLines: 1,
      maxLines: 5,
      textDirection: _direction,
      textCapitalization: .sentences,
      textInputAction: _values.of(Setting.multilineInput).value
          ? .newline
          : .send,
      // Without this the send key of the keyboard would also close it.
      onEditingComplete: _send,
      onChanged: _onChanged,
      contextMenuBuilder: _buildSelectionMenu,
      decoration: InputDecoration(
        filled: false,
        border: InputBorder.none,
        contentPadding: const EdgeInsetsDirectional.only(
          start: 16,
          top: _textPadding,
          bottom: _textPadding,
        ),
        hintText:
            _problem ?? L10n.of(context).composerMessage(shownName(_readers)),
        hintMaxLines: 1,
        hintStyle: TextStyle(color: ObbyColors.of(context).muted),
      ),
    ),
  );

  Widget _buildSelectionMenu(BuildContext context, EditableTextState field) {
    final canFormat = !_text.selection.isCollapsed;
    final format = L10n.of(context).composerFormat;
    void open() {
      field.hideToolbar();
      unawaited(_formatSelection());
    }

    if (SystemContextMenu.isSupportedByField(field)) {
      return SystemContextMenu.editableText(
        editableTextState: field,
        items: [
          ...SystemContextMenu.getDefaultItems(field),
          if (canFormat)
            IOSSystemContextMenuItemCustom(title: format, onPressed: open),
        ],
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: field.contextMenuAnchors,
      buttonItems: [
        ...field.contextMenuButtonItems,
        if (canFormat) ContextMenuButtonItem(label: format, onPressed: open),
      ],
    );
  }

  Widget _buildPrivacy(BotCall call) => SwitchListTile(
    title: Text(L10n.of(context).composerHideFromOthers),
    value: call.isPrivate,
    onChanged: (isOn) => setState(() => call.isPrivate = isOn),
  );

  /// The keyboard of a phone has its own emoji.
  Widget _buildEmojiButton(BuildContext context) {
    final mouse = RendererBinding.instance.mouseTracker;
    return ListenableBuilder(
      listenable: mouse,
      builder: (context, _) =>
          isCompact(MediaQuery.of(context)) && !mouse.mouseIsConnected
          ? const SizedBox.shrink()
          : SizedBox(
              height: _lineHeightOf(context),
              child: IconButton(
                tooltip: L10n.of(context).composerEmoji,
                color: ObbyColors.of(context).muted,
                icon: const Icon(Icons.mood_rounded),
                onPressed: _addEmoji,
              ),
            ),
    );
  }

  /// One line of the field, so that a button lines up with the last one.
  double _lineHeightOf(BuildContext context) {
    final TextStyle(:fontSize!, :height!) = Theme.of(context)
        .textTheme
        .bodyLarge!;
    final line = MediaQuery.textScalerOf(context).scale(fontSize) * height;
    return max(kMinInteractiveDimension, line + 2 * _textPadding);
  }

  Widget _buildSendButton(BuildContext context) {
    return SizedBox(
      height: _lineHeightOf(context),
      child: ValueListenableBuilder(
        valueListenable: _text,
        builder: (context, value, _) =>
            _call == null &&
                value.text.isEmpty &&
                SentTexts.of(_session, _chat).isNotEmpty
            ? IconButton(
                tooltip: L10n.of(context).composerSentBefore,
                color: ObbyColors.of(context).muted,
                icon: const Icon(Icons.history_rounded),
                onPressed: _offerSentTexts,
              )
            : IconButton(
                tooltip: L10n.of(context).composerSend,
                color: ObbyColors.of(context).accent,
                icon: const Icon(Icons.send_rounded),
                onPressed: _call != null
                    ? _runCall
                    : _canSend(value.text)
                    ? _send
                    : null,
              ),
      ),
    );
  }
}
