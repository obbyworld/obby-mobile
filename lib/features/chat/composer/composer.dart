import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/media/voice_recording.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/slashes.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/outbox.dart';
import 'package:obby_mobile/engine/saying.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/attach_sheet.dart';
import 'package:obby_mobile/features/chat/composer/attachment_tray.dart';
import 'package:obby_mobile/features/chat/composer/bot_call.dart';
import 'package:obby_mobile/features/chat/composer/bot_form.dart';
import 'package:obby_mobile/features/chat/composer/completion.dart';
import 'package:obby_mobile/features/chat/composer/enter_key.dart';
import 'package:obby_mobile/features/chat/composer/field_menu.dart';
import 'package:obby_mobile/features/chat/composer/file_problem_text.dart';
import 'package:obby_mobile/features/chat/composer/format_sheet.dart';
import 'package:obby_mobile/features/chat/composer/recording_row.dart';
import 'package:obby_mobile/features/chat/composer/refusal.dart';
import 'package:obby_mobile/features/chat/composer/sent_texts.dart';
import 'package:obby_mobile/features/chat/composer/styled_text.dart';
import 'package:obby_mobile/features/chat/composer/suggestion_list.dart';
import 'package:obby_mobile/features/chat/composer/typed_command.dart';
import 'package:obby_mobile/features/chat/composer/typing_notices.dart';
import 'package:obby_mobile/features/chat/composer/voice_button.dart';
import 'package:obby_mobile/features/chat/composer/voice_message.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_picker.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// Where the reader writes. It stays inside the height it gets.
class Composer extends StatefulWidget {
  const new({
    required this.session,
    required this.chat,
    required this.answering,
    required this.line,
    required this.quote,
    required this.onOpen,
    required this.onPerson,
    required this.onLogin,
    required this.onSound,
    this.onAsk,
    this.lock,
    super.key,
  });

  final Session session;

  /// The channel or the person, as the server spells it.
  final String chat;

  /// The message being replied to. The composer clears it.
  final ValueNotifier<ChatMessage?> answering;

  /// What to write in a chat, for the reader to send. The composer clears it.
  final ValueNotifier<({String chat, String text})?> line;

  /// Shows the message being replied to.
  final Widget Function(ChatMessage message) quote;

  /// Opens another chat, which a command led to.
  final ValueChanged<String> onOpen;

  /// Shows who somebody is, by their nick.
  final ValueChanged<String> onPerson;

  /// The reader sent the server a command that we have no screen for.
  final VoidCallback? onAsk;

  /// Lets a guest log in, who can send files after that.
  final VoidCallback onLogin;

  /// How the chat is encrypted, for where [HeaderHidden] says that nothing
  /// above the chat shows it.
  final Widget? lock;

  /// We record or play a sound, so nothing else may.
  final VoidCallback onSound;

  @override
  State<Composer> createState() => _ComposerState();
}

/// Whether there is no room for the header of the chat, as above the keyboard
/// of a phone on its side.
class HeaderHidden extends InheritedWidget {
  const new({required this.isHidden, required super.child, super.key});

  final bool isHidden;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeaderHidden>()?.isHidden ??
      false;

  @override
  bool updateShouldNotify(HeaderHidden old) => isHidden != old.isHidden;
}

/// A command that says something to somebody else, whose chat then opens.
typedef _Sent = ({String line, String? opens});

/// Why the chat takes no messages.
enum _Problem { notConnected, notInChannel, notWritable }

class _ComposerState extends State<Composer> {
  static const _writingPause = Duration(seconds: 1);
  static const _answerTime = Duration(seconds: 10);

  /// The part of the height that the text may take on a phone on its side.
  static const double _mostForText = 2 / 3;
  static const double _textPadding = 13;

  late final ValueStore _values = context.read();
  late final Drafts _drafts = context.read();
  late final Calls _calls = context.read();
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

  late final VoiceMessage _voice = VoiceMessage(
    _outbox,
    _calls,
    chat: _chat,
    onSound: widget.onSound,
    onProblem: _onVoiceProblem,
  );

  /// The part of the width that a reply takes next to the field.
  static const double _widthOfReply = 0.4;

  /// With less height than this, a reply above the field would leave no room
  /// for the messages.
  static const double _heightForReply = 200;

  /// What we sent with a command, until the engine says how that ended.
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

  /// What we answer, also when we cannot show that message.
  Answered? _answered;

  /// What joined the draft while a command or a form is in the field.
  String _later = '';

  /// The files that go out with the next message.
  List<String> _attachments = const [];

  /// Whether the reader chooses more of them, or the phone still loads those.
  bool _isPicking = false;

  /// The last answer to whether a text of this chat may reach the disk.
  bool _isKept = false;
  TextDirection? _direction;
  bool _isCommand = false;

  /// Why the last text came back, until the reader goes on.
  String? _notice;

  /// Whether only the settings of the phone still allow the microphone.
  bool _isMicrophoneBlocked = false;

  /// Whether the reader wanted to send while the chat takes no messages, and
  /// changed nothing since.
  bool _isHeld = false;

  /// How long such a message goes out by itself.
  static const _patience = Duration(minutes: 1);
  DateTime _heldUntil = clock.now();
  Timer? _heldLong;

  /// Whether we asked for encryption again, for the message that we hold.
  bool _hasOffered = false;

  /// Whether the chat was encrypted, or about to be, when we last looked.
  bool _wasSecret = false;

  /// Whether the reader saw an open chat when they sent what we hold.
  bool _isHeldOpen = false;

  Session get _session => widget.session;
  Outbox get _outbox => _session.outbox;

  late ValueListenable<TargetSummary?> _target = _session.targetOf(_chat);
  late final Listenable _changes = Listenable.merge([
    _session.state,
    _session.targets,
    _session.keys,
    _session.encryptionRequests,
  ]);
  late final ValueNotifier<_Problem?> _problem = ValueNotifier(_findProblem());

  @override
  void initState() {
    super.initState();
    final draft = _drafts.read(_session.server, _session.fold(_chat));
    _text.readRaw(draft.text);
    _direction = directionOfText(_text.text);
    _isCommand = TypedCommand.read(_text.text) != null;
    _later = draft.later;
    _answered = draft.answered;
    _attachments = draft.attachments;
    _drafts.changes.addListener(_onDraftChanged);
    _outbox.addListener(_onOutbox);
    _text.addListener(_onText);
    widget.answering.addListener(_onAnswering);
    widget.line.addListener(_onLine);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLine());
    _wasSecret = _isSecret;
    _changes.addListener(_onState);
    _target.addListener(_onState);
    if (draft.answered?.msgid case final msgid?) {
      unawaited(_findAnswered(msgid));
    }
    _events = _session.events.expand((events) => events).listen(_onEvent);
    _voice.addListener(_onVoice);
    _lifecycle = AppLifecycleListener(
      onInactive: _keepDraft,
      onHide: () => unawaited(_voice.finish()),
    );
    _values.of(Setting.keepHistory).addListener(_onKeepingChanged);
    unawaited(_storeAsAllowed());
    unawaited(_takeLostFiles());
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
    _voice
      ..removeListener(_onVoice)
      ..dispose();
    _values.of(Setting.keepHistory).removeListener(_onKeepingChanged);
    unawaited(_events.cancel());
    widget.answering.removeListener(_onAnswering);
    widget.line.removeListener(_onLine);
    _drafts.changes.removeListener(_onDraftChanged);
    _outbox.removeListener(_onOutbox);
    _heldLong?.cancel();
    _changes.removeListener(_onState);
    _target.removeListener(_onState);
    _problem.dispose();
    _completion.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onEvent(ObbyEvent event) {
    if (event case ObbyEventSendConfirmed(:final id)) {
      final sent = _sent.remove(id);
      if (sent == null) return;
      _forgetCommand();
      if (sent.opens case final chat?) _open(chat);
    } else if (event case ObbyEventSendFailed(:final id, :final reason)) {
      if (_sent.remove(id) case final sent?) _onFailed(sent.line, reason);
    } else if (event case ObbyEventModelChanged(
      change: ModelChangeNickChanged(:final from, :final to) ||
          ModelChangeChannelRenamed(:final from, :final to),
    )) {
      _onRenamed(from, to);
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
        case ObbyEventModelChanged(
          change: ModelChangeChannelParted(
            :final channel,
            why: PartedRefused(:final forwardedTo?),
          ),
        )
        when _session.fold(channel) == _joining) {
      _joining = _session.fold(forwardedTo);
    } else if (event
        case ObbyEventCommandRefused(command: 'run_bot_command', :final reason)
        when _ranCall != null) {
      _onCallRefused(reason);
    } else if (event is ObbyEventMessageWithheld && _ranCall != null) {
      _onCallRefused(null);
    } else if (_ran case final line?) {
      switch (refusalOf(event, line, L10n.of(context))) {
        case (:final reason, namesCommand: true):
          _onRefused(line, reason);
        case (:final reason, namesCommand: false):
          setState(() => _notice = reason);
        case null:
      }
    }
  }

  /// Without a [reason] its chat was encrypted before we heard of that.
  void _onCallRefused(Refusal? reason) {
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
        final texts = L10n.of(context);
        _notice = reason == null
            ? texts.composerBotNotEncryptable
            : reasonOf(reason, texts);
      }
    });
    _keepDraft();
  }

  void _onFailed(String line, SendFailure reason) {
    final texts = L10n.of(context);
    _onRefused(line, switch (reason) {
      SendFailureWithheld(:final reason) => withheldReason(reason, texts),
      SendFailureRefused(:final text) => shownName(text),
      SendFailureMissingCapability() => texts.composerNotOffered,
      SendFailureInvalid() => texts.composerInvalid,
      SendFailureTooLong() => texts.profileTooLong,
      SendFailureInsecureLink() => texts.composerInsecureLink,
      SendFailureUnanswered() => texts.composerUnanswered,
      SendFailureDisconnected() => texts.composerNotConnected,
    });
  }

  void _onRefused(String line, String reason) {
    _forgetCommand();
    setState(() => _notice = reason);
    // A password does not come back on the screen, and a command does not mix
    // with what was typed since.
    if (_text.text.isNotEmpty || canHoldSecret(line)) return;
    _text.readRaw(line);
    _keepDraft();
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

  /// The drafts have moved by now. Another chat can have had one under our new
  /// name, which then comes before our text.
  void _onRenamed(String from, String to) {
    if (_session.fold(from) == _session.fold(_chat)) {
      _chat = _completion.chat = _voice.chat = to;
      _target.removeListener(_onState);
      _target = _session.targetOf(to)..addListener(_onState);
      _onState();
    }
    _readDraft();
    if (_session.fold(to) == _session.fold(_chat)) _keepDraft();
  }

  void _onOutbox() {
    setState(() {});
    _sendHeld();
  }

  void _onVoice() => setState(() => _notice = null);

  void _onVoiceProblem(VoiceProblem problem) {
    if (!mounted) return;
    final texts = L10n.of(context);
    setState(() {
      _isMicrophoneBlocked = problem == .blocked;
      _notice = switch (problem) {
        .notAllowed || .blocked => texts.voiceNotAllowed,
        .failed => texts.voiceFailed,
        .tooLong => texts.voiceTooLong,
        .noRoom => texts.voiceNoRoom,
      };
    });
  }

  /// Files joined it, or came back with their message.
  void _onDraftChanged() {
    _readDraft();
    unawaited(_storeAsAllowed());
    final msgid = _answered?.msgid;
    if (widget.answering.value?.msgid == msgid) return;
    // What the draft answers now comes first, so nobody clears it here.
    widget.answering
      ..removeListener(_onAnswering)
      ..value = null
      ..addListener(_onAnswering);
    if (msgid != null) unawaited(_findAnswered(msgid));
  }

  /// Takes over a draft that somebody else changed, which can have put words
  /// before ours.
  void _readDraft() {
    final draft = _drafts.read(_session.server, _session.fold(_chat));
    if (draft.text != _draft.text ||
        draft.answered != _answered ||
        !listEquals(draft.attachments, _attachments)) {
      _isHeld = false;
    }
    _later = draft.later;
    if (draft.text != _draft.text) {
      if (_call != null) _cancelCall();
      final TextEditingValue(text: typed, selection: caret) = _text.value;
      _text.readRaw(draft.text);
      final added = _text.text.length - typed.length;
      final start = _text.text.endsWith(typed) ? added : 0;
      if (caret.isValid) {
        final end = _text.text.length;
        _text.selection = TextSelection(
          baseOffset: min(caret.baseOffset + start, end),
          extentOffset: min(caret.extentOffset + start, end),
        );
      }
    }
    setState(() {
      _answered = draft.answered;
      _attachments = draft.attachments;
    });
  }

  /// The text with the codes of its styles, as it is sent, kept and recalled.
  String get _raw => _text.raw(plainUntil: TypedCommand.endOfName(_text.text));

  void _onText() {
    _takeLater();
    _holdDraft();
    final direction = directionOfText(_text.text);
    final isCommand = TypedCommand.read(_text.text) != null;
    if (direction == _direction && isCommand == _isCommand) return;
    if (isCommand != _isCommand) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reconnect());
    }
    setState(() {
      _direction = direction;
      _isCommand = isCommand;
    });
  }

  /// Puts what waited for the end of a command behind what is in the field.
  void _takeLater() {
    if (_later.isEmpty || _call != null || isCommand(_text.text)) return;
    final TextSelection(:baseOffset, :extentOffset) = _text.selection;
    final hasWords = _text.text.isNotEmpty;
    final words = joinTyped([_raw, _later]);
    _later = '';
    _text.readRaw(words);
    if (hasWords && baseOffset >= 0) {
      _text.selection = TextSelection(
        baseOffset: baseOffset,
        extentOffset: extentOffset,
      );
    }
  }

  /// An open keyboard goes on as it was opened, so we open it again when the
  /// words it may correct and learn change.
  void _reconnect() {
    if (!mounted || !_focus.hasFocus) return;
    final field = _focus.context!.findAncestorStateOfType<EditableTextState>()!
      // This also takes the focus, which we ask back before it is gone.
      ..connectionClosed();
    _focus.requestFocus();
    field.requestKeyboard();
  }

  void _onAnswering() {
    final message = widget.answering.value;
    final msgid = message?.msgid;
    // The draft says who reads the answer, by the nick they have now.
    if (msgid != null && msgid == _answered?.msgid) return;
    setState(() {
      _isHeld = false;
      _answered = message == null
          ? null
          : (
              msgid: msgid,
              readers: message.context != null && !message.own
                  ? message.sender
                  : message.recipient,
              isWhisper: message.context != null,
            );
    });
    _holdDraft();
    if (message != null) _focus.requestFocus();
  }

  Future<void> _findAnswered(String msgid) async {
    final timeline = _session.timelineOf(_chat);
    final place = await timeline.placeOf(msgid);
    final window = place == null
        ? null
        : await timeline.around(place, limit: 2);
    final answered = _answered;
    if (!mounted ||
        answered?.msgid != msgid ||
        widget.answering.value != null) {
      return;
    }
    final found = window?.messages
        .map((it) => it.message)
        .firstWhereOrNull((it) => it.msgid == msgid);
    if (found != null) {
      setState(() => widget.answering.value = found);
      return;
    }
    final (msgid: _, :readers, :isWhisper) = answered!;
    setState(
      () => _answered = readers == null
          ? null
          : (msgid: null, readers: readers, isWhisper: isWhisper),
    );
    _holdDraft();
  }

  void _cancelAnswer() {
    setState(() {
      _isHeld = false;
      _answered = null;
    });
    widget.answering.value = null;
    _holdDraft();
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
    if (_notice != null || _isHeld || _outbox.problemIn(_chat) != null) {
      _dropNotice();
    }
  }

  /// What the reader wrote goes to the texts that they sent, to get it back.
  void _onLine() {
    final line = widget.line.value;
    if (!mounted || line == null) return;
    if (_session.fold(line.chat) != _session.fold(_chat)) return;
    widget.line.value = null;
    for (final written in [_later, _draft.text]) {
      if (written.trim().isNotEmpty && !canHoldSecret(written)) {
        SentTexts.add(_session, _chat, written);
      }
    }
    _later = '';
    if (_call case final call?) {
      _leaveCall();
      WidgetsBinding.instance.addPostFrameCallback((_) => call.dispose());
    }
    _leftCall = null;
    _text.readRaw(line.text);
    _onChanged(_text.text);
    if (_call == null) _focus.requestFocus();
  }

  void _dropNotice() => setState(() {
    _notice = null;
    _isHeld = false;
    _outbox.dismissProblem(_chat);
  });

  static bool _isMessage(String text) =>
      text.trim().isNotEmpty && TypedCommand.read(text) == null;

  bool _canSend(String text) => switch (TypedCommand.read(text)) {
    final command? => command.name.isNotEmpty,
    null when _outbox.preparingFor(_chat) > 0 => false,
    null => _attachments.isNotEmpty || text.trim().isNotEmpty,
  };

  void _sayTyping(TypingState state) {
    if (_problem.value == null && _values.of(Setting.sendTyping).value) {
      _session.send(CommandSetTyping(target: _chat, state: state));
    }
  }

  bool get _isConnected => _session.state.value.phase == .registered;

  void _onState() {
    _problem.value = _findProblem();
    final isSecret = _isSecret;
    if (isSecret && !_wasSecret) unawaited(_voice.finish());
    _sendHeld();
    _wasSecret = isSecret;
  }

  void _hold() {
    _heldLong?.cancel();
    _heldLong = Timer(_patience, () => setState(() {}));
    _heldUntil = clock.now().add(_patience);
    _hasOffered = false;
    _wasSecret = _isSecret;
    _isHeldOpen = !_isSecret && _session.keys.value != .loading;
    setState(() {
      _notice = null;
      _isHeld = true;
    });
  }

  void _sendHeld() {
    if (!_isHeld) return;
    if (_wasSecret && !_isSecret ||
        _isHeldOpen && _isSecret && _attachments.isNotEmpty) {
      // A text never leaves less private than it was written, and a file
      // leaves only as the reader saw.
      return setState(() => _isHeld = false);
    }
    if (!_goesOutLater || _problem.value != null) return;
    if (!_awaitsLock) return _send();
    // What we say about it depends on the lock.
    setState(() {});
    if (!_hasOffered && _isLockGone) {
      _hasOffered = true;
      _session.send(
        CommandEncryption(
          nick: _readers,
          action: const EncryptionActionStart(),
        ),
      );
    }
  }

  /// Whether the engine waits for the next message to encrypt the chat again.
  /// That is the one we hold.
  bool get _isLockGone =>
      _session.keys.value != .loading &&
      !_session.keys.value.isBlocking &&
      !_waitsForEncryption([_readers]) &&
      switch (_encryption) {
        EncryptionStateStopped() => _undecided == null,
        EncryptionStateEstablished(:final peerClosed) => peerClosed,
        EncryptionStateNone() ||
        EncryptionStateNegotiating() ||
        EncryptionStateOfferReceived() ||
        EncryptionStateKeyChanged() => false,
      };

  /// Why a private message cannot go before the reader decides something, or
  /// null when the lock can close without them.
  WithheldReason? get _undecided {
    if (_session.keys.value.isBlocking) return .keysUnavailable;
    final request = _session.encryptionRequests.value[_session.fold(_readers)];
    if (request?.isRefused ?? false) return .notReady;
    return switch (_encryption) {
      EncryptionStateKeyChanged() => .keyChanged,
      EncryptionStateStopped(:final reason) => switch (reason) {
        .sessionLost || .noResponse => null,
        .rejected ||
        .unsupportedVersion ||
        .unsupportedServer ||
        .notSeeded ||
        .keysUnavailable => .notReady,
      },
      EncryptionStateNone() ||
      EncryptionStateOfferReceived() ||
      EncryptionStateNegotiating() ||
      EncryptionStateEstablished() => null,
    };
  }

  EncryptionState get _encryption =>
      _session.targetOf(_readers).value?.encryption ??
      const EncryptionStateNone();

  /// An offer of theirs changes nothing until the reader accepts it.
  bool get _isSecret =>
      _waitsForEncryption([_readers]) || _encryption.isMeantEncrypted;

  /// Whether the engine would give a private message back to us now.
  bool get _awaitsLock =>
      !_session.isChannel(_readers) &&
      (_session.keys.value == .loading ||
          _session.keys.value.isBlocking ||
          _waitsForEncryption([_readers]) ||
          switch (_encryption) {
            EncryptionStateNone() || EncryptionStateOfferReceived() => false,
            EncryptionStateEstablished(:final peerClosed) => peerClosed,
            EncryptionStateNegotiating() ||
            EncryptionStateKeyChanged() ||
            EncryptionStateStopped() => true,
          });

  /// Nobody expects a command later, or a password for whoever has the name of
  /// a service by then.
  bool get _goesOutLater => clock.now().isBefore(_heldUntil) && _mayWait;

  bool get _mayWait =>
      _call == null &&
      TypedCommand.read(_text.text) == null &&
      !canHoldSecret(_raw) &&
      !isService(_readers);

  /// Null when the chat takes messages.
  _Problem? _findProblem() {
    if (!_isConnected) return .notConnected;
    if (!_session.isChannel(_chat)) return null;
    return switch (_target.value) {
      null || TargetSummary(memberCount: 0) => .notInChannel,
      TargetSummary(:final mayWrite) => mayWrite ? null : .notWritable,
    };
  }

  String? _sayProblem(BuildContext context) => switch (_problem.value) {
    .notConnected => L10n.of(context).composerNotConnected,
    .notInChannel => L10n.of(context).composerNotInChannel,
    .notWritable => L10n.of(context).composerNotWritable,
    null => null,
  };

  String? _sayHeld(BuildContext context) => switch (_problem.value) {
    _ when _goesOutAlone => L10n.of(context).composerSendsLater,
    null when !_awaitsLock => null,
    null => withheldReason(_undecided ?? .notReady, L10n.of(context)),
    _ => _sayProblem(context),
  };

  /// Whether what we hold still goes out without the reader.
  bool get _goesOutAlone =>
      _isHeld &&
      _goesOutLater &&
      switch (_problem.value) {
        null => _awaitsLock && _undecided == null,
        .notConnected || .notInChannel => true,
        .notWritable => false,
      };

  String? _sayFileProblem(BuildContext context) =>
      switch (_outbox.problemIn(_chat)) {
        final problem? => textOfFileProblem(problem, L10n.of(context)),
        null => null,
      };

  Draft get _draft => Draft(
    text: _call?.line ?? _raw,
    later: _later,
    answered: _answered,
    attachments: _attachments,
  );

  int get _preparing => _outbox.preparingFor(_chat) + (_isPicking ? 1 : 0);

  ValueNotifier<bool> get _picking => _values.of(
    Setting.picking,
    server: _session.server,
    chat: _session.fold(_chat),
  );

  void _offerFiles() => unawaited(
    showAttachSheet(
      context,
      sources: _sources,
      onPick: _pick,
      onLogin: _outbox.sendingTo(_readers) == .needsLogin
          ? widget.onLogin
          : null,
    ),
  );

  /// The camera of the system takes the camera and the microphone away from a
  /// call.
  Iterable<FileSource> get _sources => FileSource.values.where(
    (source) => switch (source) {
      .library || .files => true,
      .camera => _calls.running?.picture.wish != .camera,
      .videoCamera => _calls.running == null,
    },
  );

  Future<void> _pick(FileSource source) async {
    final picking = _picking..value = true;
    await _attach(pickFrom(source));
    picking.value = false;
  }

  Future<void> _paste(Future<File?> picture) => _attach(
    picture.then(
      (file) => file == null
          ? throw PlatformException(code: 'no_picture')
          : namePictures([file]),
    ),
  );

  /// The files join the draft also when the reader left the chat meanwhile.
  Future<void> _attach(Future<List<ReceivedFile>> picking) async {
    setState(() => _isPicking = true);
    try {
      final picked = await picking;
      if (picked.isNotEmpty) unawaited(_outbox.attach(_chat, picked));
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _notice = textOfPickProblem(error, L10n.of(context)));
      }
    } on FileSystemException {
      if (mounted) setState(() => _notice = L10n.of(context).fileNoRoom);
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  /// Android can end the app while the camera is open.
  Future<void> _takeLostFiles() async {
    if (!_picking.value) return;
    _picking.value = false;
    final lost = await findLostFiles();
    if (lost.isNotEmpty) unawaited(_outbox.attach(_chat, lost));
  }

  void _pastePicture() => unawaited(_paste(takeCopiedPicture()));

  void _removeAttachment(int index) {
    _drafts.delete(_attachments[index]);
    setState(() {
      _isHeld = false;
      _attachments = [..._attachments]..removeAt(index);
    });
    _keepDraft();
  }

  void _holdDraft() =>
      _drafts.hold(_session.server, _session.fold(_chat), _draft);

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

  void _store(CaseFolded chat, Draft draft) =>
      _drafts.write(_session.server, chat, draft, isKept: _mayKeep(draft));

  bool _mayKeep(Draft draft) =>
      _isKept &&
      TypedCommand.read(draft.text) == null &&
      !canHoldSecret(draft.text);

  /// Takes the [command] out of the field, and asks for what the bot needs.
  void _startCall(OfferedCommand offered, TypedCommand command) {
    final call = BotCall(offered, rest: withoutCodes(command.rest));
    _call = call;
    _text.clear();
    if (call.takesPassword) _forgetTyped();
    _completion.close();
    _typing.end();
    for (final field in call.fields.values) {
      field.text.addListener(_holdDraft);
    }
    _holdDraft();
    _dropNotice();
  }

  void _runCall() {
    final call = _call!;
    if (!_isConnected) return _hold();
    setState(call.check);
    if (call.problems.isNotEmpty) return call.focus();
    final command = call.toCommand(_chat);
    if (_againstEncryption([command]) case final reason?) {
      setState(() => _notice = reason);
      return;
    }
    _forgetCommand();
    _session.send(command);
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
    _takeLater();
    _dropNotice();
    _keepDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  /// The field remembers what was typed to undo it, until it gets another
  /// controller. The keyboard writes to the old one until the next frame.
  void _forgetTyped() {
    final before = _text;
    final text = StyledText()
      ..readRaw(before.raw())
      ..value = before.value
      ..addListener(_onText);
    before
      ..removeListener(_onText)
      ..addListener(() => text.value = before.value);
    _completion.follow(text);
    setState(() => _text = text);
    WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
  }

  /// Whether the reader asked to encrypt what one of these people gets, and
  /// that has not begun.
  bool _waitsForEncryption(Iterable<String> readers) => readers
      .map(_session.fold)
      .any(_session.encryptionRequests.value.containsKey);

  /// Why [commands] would say in the open what the reader wants encrypted.
  String? _againstEncryption(List<Command> commands) {
    final texts = L10n.of(context);
    if (_waitsForEncryption(commands.expand(readersIn))) {
      return texts.composerNotEncrypted;
    }
    final unencrypted = commands
        .map((it) => unencryptedIn(it, showsEncrypted: _session.showsEncrypted))
        .nonNulls
        .firstOrNull;
    return switch (unencrypted) {
      null => null,
      .botCommand => texts.composerBotNotEncryptable,
      .notice => texts.composerNoticeNotEncryptable,
      .other => texts.composerCommandNotEncryptable,
    };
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
        : command?.resolve(
                chat: _chat,
                isChannel: _session.isChannel,
                showsEncrypted: _session.showsEncrypted,
                say: (text, kind) =>
                    _session.say(_chat, text, answered: _answered, kind: kind),
              ) ??
              (
                commands: [
                  _session.say(_chat, messageOf(text), answered: _answered),
                ],
                missing: null,
              );
    if (missing != null) {
      setState(() => _notice = _noticeOfMissing(missing, '/${command!.name}'));
      return;
    }
    final saysHere = command == null || command.name == 'me';
    final problem = _problem.value;
    if (problem == .notConnected || saysHere && problem != null) {
      return _hold();
    }
    if (_session.isEncrypted != true && commands.any(isOperatorLogin)) {
      setState(() => _notice = L10n.of(context).accountNotEncrypted);
      return;
    }
    // The engine would give it back, and ask for the lock that it waits for.
    if (saysHere &&
        _mayWait &&
        _awaitsLock &&
        _undecided == null &&
        (_isHeld || !_waitsForEncryption([_readers]))) {
      _hold();
      return _sendHeld();
    }
    _isHeld = false;
    if (_againstEncryption(commands) case final reason?) {
      setState(() => _notice = reason);
      return;
    }
    if (!saysHere) _awaitAnswer(text, commands);
    final hasFiles = command == null && _attachments.isNotEmpty;
    if (hasFiles) {
      _outbox.send(_chat, _draft, isKept: _mayKeep(_draft));
      _attachments = const [];
    }
    for (final command in hasFiles ? const <Command>[] : commands) {
      if (command case CommandSend(:final id, :final target, :final context)
          when !saysHere) {
        _sent[id] = (line: text, opens: context == null ? target : null);
      }
      if (command is CommandSendRawLine) widget.onAsk?.call();
      // Their profile asks the server and shows the answer.
      if (command case CommandWhois(:final nick)) {
        widget.onPerson(nick);
      } else {
        _session.send(command);
      }
    }
    if (saysHere) {
      _cancelAnswer();
      if (_session.state.value.me.away != null) {
        _session.send(const CommandSetAway());
      }
    }
    _text.clear();
    canHoldSecret(text) ? _forgetTyped() : SentTexts.add(_session, _chat, text);
    _typing.end();
    _dropNotice();
    _keepDraft();
  }

  /// Who reads what we say. An answer to a message that only some people read
  /// goes to the same people.
  String get _readers => _answered?.readers ?? _chat;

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
    if (event.logicalKey == .escape && _answered != null) {
      _cancelAnswer();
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
            builder: (context, constraints) {
              final hasRoom = constraints.maxHeight >= _heightForReply;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      reverse: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildNotice(),
                          if (hasRoom && _answered != null)
                            _buildAnswered(
                              const EdgeInsets.fromLTRB(4, 4, 0, 0),
                            ),
                          if (_call case final call?)
                            BotForm(
                              call,
                              session: _session,
                              chat: _chat,
                              onRun: _runCall,
                              onCancel: _cancelCall,
                            ),
                          if (_attachments.isNotEmpty || _preparing > 0)
                            AttachmentTray(
                              _attachments.map(_drafts.fileOf).toList(),
                              preparing: _preparing,
                              onRemove: _removeAttachment,
                              onLeave: _focus.requestFocus,
                              onSound: widget.onSound,
                            ),
                        ],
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
                        if (HeaderHidden.of(context)) ?widget.lock,
                        if (!hasRoom && _answered != null)
                          SizedBox(
                            width: constraints.maxWidth * _widthOfReply,
                            child: SingleChildScrollView(
                              child: _buildAnswered(
                                const EdgeInsets.fromLTRB(4, 2, 0, 2),
                              ),
                            ),
                          ),
                        if (_voice.recording != null)
                          _buildDiscardButton(context)
                        else if (_call == null)
                          _buildAttachButton(context),
                        // It stays the same field when a reply comes before it.
                        Expanded(
                          key: const ValueKey('field'),
                          child: switch (_call) {
                            null => _buildFieldOrRecording(context),
                            final call when call.canBePrivate => _buildPrivacy(
                              call,
                            ),
                            _ => const SizedBox.shrink(),
                          },
                        ),
                        if (_call == null && _voice.recording == null)
                          _buildEmojiButton(context),
                        _buildSendButton(context),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _buildAnswered(EdgeInsets padding) {
    final texts = L10n.of(context);
    final name = shownName(_readers);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: switch (widget.answering.value) {
              final message? => widget.quote(message),
              null => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  _answered!.isWhisper
                      ? texts.chatWhisperTo(name)
                      : texts.composerMessage(name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            },
          ),
          IconButton(
            tooltip: texts.composerCancelReply,
            color: ObbyColors.of(context).muted,
            icon: const Icon(Icons.close_rounded),
            onPressed: _cancelAnswer,
          ),
        ],
      ),
    );
  }

  Widget _buildNotice() => ValueListenableBuilder(
    valueListenable: _problem,
    builder: (context, _, _) => switch (_notice ??
        (_isHeld ? _sayHeld(context) : null) ??
        _sayFileProblem(context)) {
      null => const SizedBox.shrink(),
      final notice
          when _isMicrophoneBlocked &&
              notice == L10n.of(context).voiceNotAllowed =>
        ActionStrip(
          notice,
          action: L10n.of(context).callsOpenSettings,
          onAction: CallPhone.openSettings,
        ),
      final notice => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Semantics(
          liveRegion: true,
          child: Text(
            notice,
            style: Theme.of(context).textTheme.bodySmall!.copyWith(
              color: _notice == null && _goesOutAlone
                  ? ObbyColors.of(context).muted
                  : ObbyColors.of(context).danger,
            ),
          ),
        ),
      ),
    },
  );

  /// Whether the keyboard may correct and learn the words. A command can hold a
  /// password.
  bool get _helps => !_isCommand && !isService(_chat);

  /// The field stays below a recording, so the keyboard stays where it is and
  /// nothing moves under the finger.
  Widget _buildFieldOrRecording(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Visibility(
        visible: _voice.recording == null,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        maintainFocusability: true,
        child: Semantics(
          // Without buttons beside it the whole page would become the field.
          container: true,
          child: _buildField(context),
        ),
      ),
      if (_voice.recording case final recording?)
        Positioned.fill(child: RecordingRow(recording)),
    ],
  );

  Widget _buildDiscardButton(BuildContext context) => SizedBox(
    height: _lineHeightOf(context),
    child: IconButton(
      tooltip: L10n.of(context).voiceDiscard,
      color: ObbyColors.of(context).muted,
      icon: const Icon(Icons.delete_outline_rounded),
      onPressed: () => unawaited(_voice.discard()),
    ),
  );

  Widget _buildField(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _problem,
      _values.of(Setting.multilineInput),
    ]),
    builder: (context, _) => Actions(
      actions: {PasteTextIntent: PasteAction(_pastePicture)},
      child: TextField(
        autocorrect: _helps,
        enableSuggestions: _helps,
        enableIMEPersonalizedLearning: _helps,
        smartDashesType: _helps ? .enabled : .disabled,
        smartQuotesType: _helps ? .enabled : .disabled,
        controller: _text,
        focusNode: _focus,
        minLines: 1,
        maxLines: 5,
        textDirection: _direction,
        textCapitalization: .sentences,
        inputFormatters: [
          if (_voice.recording != null)
            TextInputFormatter.withFunction((before, _) => before),
        ],
        textInputAction: _values.of(Setting.multilineInput).value
            ? .newline
            : .send,
        // Without this the send key of the keyboard would also close it.
        onEditingComplete: _send,
        onChanged: _onChanged,
        contextMenuBuilder: (_, field) => FieldMenu(
          field,
          onFormat: _text.selection.isCollapsed
              ? null
              : () {
                  field.hideToolbar();
                  unawaited(_formatSelection());
                },
          onPastePicture: () {
            field.hideToolbar();
            _pastePicture();
          },
        ),
        contentInsertionConfiguration: ContentInsertionConfiguration(
          // It also names where the picture comes from, which we never ask.
          onContentInserted: (content) => unawaited(
            _paste(switch (content.data) {
              final picture? => savePicture(picture),
              null => Future.value(),
            }),
          ),
        ),
        decoration: InputDecoration(
          filled: false,
          border: InputBorder.none,
          contentPadding: const EdgeInsetsDirectional.only(
            start: 16,
            top: _textPadding,
            bottom: _textPadding,
          ),
          hintText:
              _sayProblem(context) ??
              L10n.of(context).composerMessage(shownName(_readers)),
          hintMaxLines: 1,
          hintStyle: TextStyle(color: ObbyColors.of(context).muted),
        ),
      ),
    ),
  );

  Widget _buildPrivacy(BotCall call) => SwitchListTile(
    title: Text(L10n.of(context).composerHideFromOthers),
    value: call.isPrivate,
    onChanged: (isOn) => setState(() => call.isPrivate = isOn),
  );

  /// The state of the connection and of the chat decides about it.
  Widget _buildAttachButton(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _session.state,
      _session.targets,
      _session.keys,
    ]),
    builder: (context, _) => switch (_outbox.sendingTo(_readers)) {
      .offered || .needsLogin => SizedBox(
        height: _lineHeightOf(context),
        child: IconButton(
          tooltip: L10n.of(context).fileAttach,
          color: ObbyColors.of(context).muted,
          icon: const Icon(Icons.add_rounded),
          onPressed: _offerFiles,
        ),
      ),
      .notEncrypted ||
      .keysBlocked ||
      .notHere ||
      .notOffered => const SizedBox.shrink(),
    },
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

  Widget _buildSendButton(BuildContext context) => ValueListenableBuilder(
    valueListenable: _calls.current,
    builder: (context, call, _) => ListenableBuilder(
      listenable: Listenable.merge([
        _text,
        _session.state,
        _session.targets,
        _session.keys,
        call?.phase,
      ]),
      builder: (context, _) {
        final texts = L10n.of(context);
        final isEmpty =
            _call == null &&
            _text.text.isEmpty &&
            _attachments.isEmpty &&
            _preparing == 0;
        final isRecording = _voice.recording != null;
        final canRecord =
            isEmpty &&
            _calls.running == null &&
            _outbox.sendingTo(_readers) == .offered &&
            _outbox.mayTake(_readers, VoiceRecording.ending);
        final hasSent = SentTexts.of(_session, _chat).isNotEmpty;
        return SizedBox(
          height: _lineHeightOf(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isEmpty && hasSent && !isRecording)
                IconButton(
                  tooltip: texts.composerSentBefore,
                  color: ObbyColors.of(context).muted,
                  icon: const Icon(Icons.history_rounded),
                  onPressed: _offerSentTexts,
                ),
              if (isRecording || canRecord)
                VoiceButton(_voice, key: const ValueKey('voice'))
              else if (!isEmpty || !hasSent)
                TooltipTheme(
                  // A slow tap would show it in place of sending.
                  data: TooltipTheme.of(context)
                      .copyWith(triggerMode: TooltipTriggerMode.manual),
                  child: IconButton(
                    tooltip: texts.composerSend,
                    color: ObbyColors.of(context).accent,
                    icon: const Icon(Icons.send_rounded),
                    onPressed: _call != null
                        ? _runCall
                        : _canSend(_text.text)
                        ? _send
                        : null,
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
