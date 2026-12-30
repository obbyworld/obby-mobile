import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/completion.dart';
import 'package:obby_mobile/features/chat/composer/reply_quote.dart';
import 'package:obby_mobile/features/chat/composer/suggestion_list.dart';
import 'package:obby_mobile/features/chat/composer/typing_notices.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// Where the reader writes. It stays inside the height it gets.
class Composer extends StatefulWidget {
  const new({
    required this.session,
    required this.chat,
    required this.answering,
    super.key,
  });

  final Session session;

  /// The channel or the person, as the server spells it.
  final String chat;

  /// The message being replied to. The composer clears it.
  final ValueNotifier<ChatMessage?> answering;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  static const _writingPause = Duration(seconds: 1);

  /// The part of the height that the text may take on a phone on its side.
  static const double _mostForText = 2 / 3;
  static const double _textPadding = 13;

  late final ValueStore _values = context.read();
  late final Drafts _drafts = context.read();
  late final StreamSubscription<ObbyEvent> _events;
  late final AppLifecycleListener _lifecycle;
  final TextEditingController _text = TextEditingController();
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
  final Map<int, ({String text, ChatMessage? answering})> _sent = {};

  /// It changes when the channel or the person gets a new name.
  late String _chat = widget.chat;
  Timer? _draftSoon;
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
    _write(_drafts.read(_session.server, _session.fold(_chat)).text);
    _direction = directionOfText(_text.text);
    _text.addListener(_followDirection);
    widget.answering.addListener(_onAnswering);
    _events = _session.events.expand((events) => events).listen(_onEvent);
    _lifecycle = AppLifecycleListener(onInactive: _keepDraft);
  }

  @override
  void dispose() {
    _keepDraft();
    _typing.dispose();
    _lifecycle.dispose();
    unawaited(_events.cancel());
    widget.answering.removeListener(_onAnswering);
    _completion.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onEvent(ObbyEvent event) {
    if (event case ObbyEventSendConfirmed(:final id)) {
      _sent.remove(id);
    } else if (event case ObbyEventSendFailed(:final id, :final reason)) {
      final sent = _sent.remove(id);
      if (sent == null || reason is! SendFailureWithheld) return;
      final notice = _noticeOf(reason.reason);
      if (notice != null) _takeBack(sent.text, sent.answering, notice);
    } else if (event
        case ObbyEventModelChanged(
          change: ModelChangeNickChanged(:final from, :final to) ||
              ModelChangeChannelRenamed(:final from, :final to),
        )
        when _session.fold(from) == _session.fold(_chat)) {
      _follow(to);
    }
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
    _write([text, if (_text.text.isNotEmpty) _text.text].join('\n'));
    widget.answering.value ??= answering;
    setState(() => _notice = notice);
    _keepDraft();
  }

  void _follow(String newName) {
    _saveDraft(const Draft());
    setState(() => _chat = _completion.chat = newName);
    _keepDraft();
  }

  void _write(String text) => _text.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  void _followDirection() {
    final direction = directionOfText(_text.text);
    if (direction != _direction) setState(() => _direction = direction);
  }

  void _onAnswering() {
    if (widget.answering.value != null) _focus.requestFocus();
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
      text.trim().isNotEmpty &&
      (!text.startsWith('/') || text.startsWith('//'));

  void _sayTyping(TypingState state) {
    if (_hasTags && _problem == null && _values.of(Setting.sendTyping).value) {
      _session.send(CommandSetTyping(target: _chat, state: state));
    }
  }

  bool get _hasTags =>
      _session.state.value.caps.any((cap) => cap.name == 'message-tags');

  /// Why the chat takes no messages now, or null when it does.
  String? get _problem {
    final texts = L10n.of(context);
    if (_session.state.value.phase != .registered) {
      return texts.composerNotConnected;
    }
    final prefixes = _values
        .of(Setting.channelPrefixes, server: _session.server)
        .value;
    final key = _session.fold(_chat);
    final isIn =
        !prefixes.split('').any(_chat.startsWith) ||
        _session.targets.value.any(
          (it) => it.memberCount > 0 && _session.fold(it.name) == key,
        );
    return isIn ? null : texts.composerNotInChannel;
  }

  void _keepDraft() {
    _draftSoon?.cancel();
    _saveDraft(Draft(text: _text.text, replyTo: widget.answering.value?.msgid));
  }

  void _saveDraft(Draft draft) =>
      _drafts.write(_session.server, _session.fold(_chat), .historyOff, draft);

  void _send() {
    final text = _text.text;
    if (!_isMessage(text)) return;
    if (_problem != null) {
      setState(() => _isHeld = true);
      return;
    }
    final id = Session.newId();
    final answering = widget.answering.value;
    _sent[id] = (text: text, answering: answering);
    _session.send(
      CommandSend(
        id: id,
        target: _chat,
        text: text,
        // The engine refuses a reply that the server cannot carry.
        replyTo: _hasTags ? answering?.msgid : null,
      ),
    );
    _text.clear();
    widget.answering.value = null;
    _typing.end();
    _dropNotice();
    _keepDraft();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    if (!_isChoosingCharacters && _completes(event)) return .handled;
    if (_isEnter(event) && !_isChoosingCharacters && _sendsOnEnter) {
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
      case _ when _isEnter(event) || event.logicalKey == .tab:
        _accept(_completion.suggestions[_completion.chosen]);
      case _:
        return false;
    }
    return true;
  }

  void _accept(Suggestion suggestion) {
    _completion.accept(suggestion);
    _onTyped(_text.text);
  }

  /// Some keyboards on the screen of Android report their Enter as a key event
  /// too, and only one on real keys names the physical key.
  static bool _isEnter(KeyEvent event) =>
      event.physicalKey == PhysicalKeyboardKey.enter ||
      event.physicalKey == PhysicalKeyboardKey.numpadEnter;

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
                      Expanded(child: _buildField(context)),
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
            : ReplyQuote(
                message,
                onCancel: () => widget.answering.value = null,
              ),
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
      onChanged: _onTyped,
      decoration: InputDecoration(
        filled: false,
        border: InputBorder.none,
        contentPadding: const EdgeInsetsDirectional.only(
          start: 16,
          top: _textPadding,
          bottom: _textPadding,
        ),
        hintText:
            _problem ?? L10n.of(context).composerMessage(shownName(_chat)),
        hintMaxLines: 1,
        hintStyle: TextStyle(color: ObbyColors.of(context).muted),
      ),
    ),
  );

  /// As high as one line of the field, so it lines up with the last one.
  Widget _buildSendButton(BuildContext context) {
    final TextStyle(:fontSize!, :height!) = Theme.of(context)
        .textTheme
        .bodyLarge!;
    final line = MediaQuery.textScalerOf(context).scale(fontSize) * height;
    return SizedBox(
      height: max(kMinInteractiveDimension, line + 2 * _textPadding),
      child: ValueListenableBuilder(
        valueListenable: _text,
        builder: (context, value, _) => IconButton(
          tooltip: L10n.of(context).composerSend,
          color: ObbyColors.of(context).accent,
          icon: const Icon(Icons.send_rounded),
          onPressed: _isMessage(value.text) ? _send : null,
        ),
      ),
    );
  }
}
