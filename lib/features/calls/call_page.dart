import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';
import 'package:obby_mobile/features/calls/call_controls.dart';
import 'package:obby_mobile/features/calls/call_grid.dart';
import 'package:obby_mobile/features/calls/call_texts.dart';
import 'package:obby_mobile/features/calls/call_tile.dart';
import 'package:obby_mobile/features/calls/caller.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/emoji/emoji_picker.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/row_height.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// The call in full. It closes when the reader leaves the call, and leaving
/// the page keeps the call.
class CallPage extends StatefulWidget {
  const new(this.calls, {required this.picturesOf, super.key});

  final Calls calls;
  final AvatarBuilder Function(String server) picturesOf;

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  @override
  void initState() {
    super.initState();
    widget.calls.current.addListener(_onCall);
  }

  @override
  void dispose() {
    widget.calls.current.removeListener(_onCall);
    super.dispose();
  }

  /// A sheet may stand above the page.
  void _onCall() {
    if (widget.calls.current.value != null) return;
    final page = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((route) => route == page)
      ..pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      minimum: const EdgeInsets.all(8),
      child: ValueListenableBuilder(
        valueListenable: widget.calls.current,
        builder: (context, call, _) => call == null
            ? const SizedBox.expand()
            : ListenableBuilder(
                listenable: call.phase,
                builder: (context, _) => _buildPhase(context, call),
              ),
      ),
    ),
  );

  Widget _buildPhase(BuildContext context, Call call) {
    final l10n = L10n.of(context);
    return switch (call.phase.value) {
      CallNeedsConsent(:final relays, :final isDirect) => _Question(
        call,
        icon: Icons.shield_outlined,
        text: [
          if (relays.isNotEmpty) l10n.callsAskRelay(relays.join(', ')),
          if (isDirect) l10n.callsAskDirect,
        ].join('\n\n'),
        action: l10n.callsJoin,
        onAction: call.consent,
        no: l10n.cancel,
        onNo: widget.calls.leave,
      ),
      CallOver(:final reason) => _Question(
        call,
        icon: Icons.call_end_rounded,
        text: whyOver(l10n, reason) ?? '',
        action: l10n.callsJoinAgain,
        onAction: widget.calls.rejoin,
        no: l10n.close,
        onNo: widget.calls.leave,
      ),
      CallJoining() || CallRunning() || CallReturning() => _Stage(
        key: ValueKey(call),
        call,
        pictures: widget.picturesOf(call.session.server),
        onLeave: widget.calls.leave,
      ),
    };
  }
}

class _Header extends StatelessWidget {
  const new(this.call);

  final Call call;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        IconButton(
          tooltip: L10n.of(context).accountBack,
          onPressed: Navigator.of(context).pop,
          icon: const Icon(Icons.expand_more_rounded),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: OneLine(
                  shownName(call.channel),
                  style: text.titleMedium!.mono,
                ),
              ),
              if (call.phase.value
                  case CallJoining() || CallRunning() || CallReturning())
                ListenableBuilder(
                  listenable: call.session.state,
                  builder: (context, _) => Semantics(
                    liveRegion: true,
                    child: OneLine(
                      statusOf(L10n.of(context), call),
                      style: text.bodySmall,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Something the reader decides before the call goes on.
class _Question extends StatelessWidget {
  const new(
    this.call, {
    required this.icon,
    required this.text,
    required this.action,
    required this.onAction,
    required this.no,
    required this.onNo,
  });

  final Call call;
  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onAction;
  final String no;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _Header(call),
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  Icon(icon, size: 40),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 56),
                    ),
                    onPressed: onAction,
                    child: Text(action),
                  ),
                  TextButton(onPressed: onNo, child: Text(no)),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// The people and the buttons.
class _Stage extends StatefulWidget {
  const new(
    this.call, {
    required this.pictures,
    required this.onLeave,
    super.key,
  });

  final Call call;
  final AvatarBuilder pictures;
  final VoidCallback onLeave;

  @override
  State<_Stage> createState() => _StageState();
}

class _StageState extends State<_Stage> {
  static const _reactionShows = Duration(seconds: 4);

  late final ValueStore _values = context.read();
  late final StreamSubscription<void> _events;
  final Map<CaseFolded, ({String emoji, Timer over})> _reactions = {};

  /// Whose picture has the screen for itself.
  CaseFolded? _alone;

  Call get _call => widget.call;

  @override
  void initState() {
    super.initState();
    _events = _call.session.events.expand((events) => events).listen((event) {
      if (event case ObbyEventVoice(
        signal: VoiceSignalReact(:final member?, :final emoji),
      )) {
        _showReaction(_call.session.fold(member), emoji);
      } else if (event case ObbyEventVoice(signal: VoiceSignalError())) {
        _showRefusal();
      }
    });
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    for (final reaction in _reactions.values) {
      reaction.over.cancel();
    }
    super.dispose();
  }

  void _showRefusal() =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(L10n.of(context).callsRefused)));

  /// Anybody can write what they want where the emoji should be.
  void _showReaction(CaseFolded member, String emoji) {
    if (emoji.isEmpty) return;
    _reactions[member]?.over.cancel();
    setState(
      () => _reactions[member] = (
        emoji: shownName(emoji).characters.take(1).toString(),
        over: Timer(
          _reactionShows,
          () => setState(() => _reactions.remove(member)),
        ),
      ),
    );
  }

  Future<void> _react(CaseFolded me) async {
    final emoji = await pickEmoji(
      context,
      recent: _values.of(Setting.recentEmojis),
      tone: _values.of(Setting.emojiTone),
    );
    if (emoji == null || !mounted) return;
    _call.react(emoji);
    // The server tells everybody but us.
    _showReaction(me, emoji);
  }

  void _switchCamera() {
    final facing = _values.of(Setting.cameraFacing);
    facing.value = facing.value == .front ? .back : .front;
    _call.picture
      ..wish = null
      ..wish = .camera;
  }

  void _onPerson(Caller caller) {
    final l10n = L10n.of(context);
    void watch() =>
        setState(() => _alone = _alone == caller.id ? null : caller.id);
    final role = _roleAction(caller);
    if (role == null) return watch();
    unawaited(
      showRowSheet(
        context,
        title: shownName(caller.nick),
        actions: [
          if (caller.picture != null)
            RowAction(
              label: _alone == caller.id
                  ? l10n.callsExitFull
                  : l10n.callsWatchFull,
              icon: _alone == caller.id
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              onPressed: watch,
            ),
          role,
        ],
      ),
    );
  }

  /// Who streams decides who else may.
  RowAction? _roleAction(Caller caller) {
    final room = _call.session.state.value.call;
    if (room?.kind != .stream || !_call.isPublisher.value) return null;
    final l10n = L10n.of(context);
    return caller.isPublisher
        ? RowAction(
            label: l10n.callsDemote,
            icon: Icons.visibility_outlined,
            onPressed: () => _call.demote(caller.nick),
          )
        : RowAction(
            label: l10n.callsInvite,
            icon: Icons.podcasts_rounded,
            onPressed: () => _call.promote(caller.nick),
          );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _call.session.state,
      _call.isPublisher,
      _call.pictures,
      _call.sound.now,
      _call.picture.now,
      _values.of(Setting.cameraFacing),
    ]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, room) {
        final callers = callersOf(_call);
        final isLow = room.maxHeight < 420 && room.maxWidth > room.maxHeight;
        final controls = _buildControls(
          callers.last,
          isLow ? Axis.vertical : Axis.horizontal,
        );
        final people = Column(
          spacing: 8,
          children: [
            _Header(_call),
            Expanded(child: _buildPeople(callers)),
            ?_buildViewers(callers),
            ..._buildProblems(),
          ],
        );
        return isLow
            ? Row(
                spacing: 12,
                children: [
                  Expanded(child: people),
                  controls,
                ],
              )
            : Column(
                spacing: 12,
                children: [
                  Expanded(child: people),
                  controls,
                ],
              );
      },
    ),
  );

  Widget _buildControls(Caller me, Axis axis) {
    final isRunning = _call.phase.value is CallRunning;
    final isPublisher = _call.isPublisher.value;
    return CallControls(
      axis: axis,
      sound: isPublisher ? _call.sound : null,
      picture: isPublisher ? _call.picture : null,
      isHandUp: me.isHandUp,
      onRaiseHand: isRunning ? () => _call.raiseHand(isUp: !me.isHandUp) : null,
      onReact: isRunning ? () => unawaited(_react(me.id)) : null,
      onLeave: widget.onLeave,
    );
  }

  Widget _buildPeople(List<Caller> callers) {
    // Nobody hears or sees us now, and we do not know who is still there.
    if (_call.phase.value is CallReturning) {
      return const Center(child: CircularProgressIndicator());
    }
    final alone = callers
        .where((it) => it.id == _alone && it.picture != null)
        .firstOrNull;
    if (alone != null) return _buildTile(alone, isAlone: true);
    final shown = [
      for (final caller in callers)
        if (caller.isPublisher) caller,
    ];
    return CallGrid(
      count: shown.length,
      itemBuilder: (context, index) => _buildTile(shown[index]),
    );
  }

  Widget _buildTile(Caller caller, {bool isAlone = false}) {
    final Caller(:id, :isMe, :picture, :isScreen) = caller;
    final sendsCamera = isMe && picture != null && !isScreen;
    return CallTile(
      key: ValueKey(id),
      caller,
      person: _call.session.personOf(caller.nick),
      pictures: widget.pictures,
      reaction: _reactions[id]?.emoji,
      isMirrored:
          sendsCamera && _values.of(Setting.cameraFacing).value == .front,
      isAlone: isAlone,
      onTap: picture == null && _roleAction(caller) == null
          ? null
          : () => _onPerson(caller),
      onSwitchCamera: sendsCamera ? _switchCamera : null,
    );
  }

  Widget? _buildViewers(List<Caller> callers) {
    final viewers = [
      ...callers.where((it) => !it.isPublisher && it.isHandUp),
      ...callers.where((it) => !it.isPublisher && !it.isHandUp),
    ];
    if (viewers.isEmpty || _call.phase.value is! CallRunning) return null;
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    return SizedBox(
      height: rowHeightOf(context, [text.labelLarge]) + 8,
      child: Row(
        spacing: 8,
        children: [
          Text(l10n.callsViewers(viewers.length), style: text.labelMedium),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: viewers.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => _buildViewer(viewers[index]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewer(Caller viewer) {
    final reaction = _reactions[viewer.id]?.emoji;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        if (viewer.isHandUp)
          Icon(
            Icons.back_hand_rounded,
            size: 16,
            color: ObbyColors.of(context).accent,
            semanticLabel: L10n.of(context).callsHandUp,
          ),
        Text([?reaction, shownName(viewer.nick)].join(' ')),
      ],
    );
    return Center(
      child: _roleAction(viewer) == null
          ? Chip(label: label)
          : ActionChip(label: label, onPressed: () => _onPerson(viewer)),
    );
  }

  /// What the reader wanted to send and cannot.
  List<Widget> _buildProblems() {
    final l10n = L10n.of(context);
    return [
      for (final text in [
        ?switch (_call.sound.now.value.state) {
          CaptureState.denied => l10n.callsMicrophoneDenied,
          CaptureState.failed => l10n.callsMicrophoneFailed,
          CaptureState.off || CaptureState.starting || CaptureState.on => null,
        },
        ?switch (_call.picture.now.value.state) {
          CaptureState.denied => l10n.callsCameraDenied,
          CaptureState.failed => l10n.callsCameraFailed,
          CaptureState.off || CaptureState.starting || CaptureState.on => null,
        },
      ])
        ActionStrip(text),
    ];
  }
}
