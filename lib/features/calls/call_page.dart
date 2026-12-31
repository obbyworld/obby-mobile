import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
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
    final page = ModalRoute.of(context)!;
    // The page still listens while it closes.
    if (!page.isActive) return;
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
          if (relays.isNotEmpty)
            l10n.callsAskRelay(
              shownName(nameOfServer(context.read(), call.session.server)),
              relays.join(', '),
            ),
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
        phone: widget.calls.phone,
        pictures: widget.picturesOf(call.session.server),
        onLeave: widget.calls.leave,
      ),
    };
  }
}

class _Header extends StatelessWidget {
  const new(this.call, {this.action});

  final Call call;
  final Widget? action;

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
                child: OneLine(titleOf(call), style: text.titleMedium!.mono),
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
        ?action,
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
    required this.phone,
    required this.pictures,
    required this.onLeave,
    super.key,
  });

  final Call call;
  final CallPhone phone;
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

  /// Each part below listens only for what it shows of them, since something
  /// changes all the time while people talk.
  late final ValueNotifier<List<Caller>> _callers = ValueNotifier(
    callersOf(_call),
  );
  late final Listenable _sources = Listenable.merge([
    _call.session.state,
    _call.isPublisher,
    _call.pictures,
    _call.sound.now,
    _call.picture.now,
  ]);
  void _readCallers() {
    _callers.value = callersOf(_call);
    _watchPictures();
  }

  bool _hasPictures = false;

  void _watchPictures() {
    final hasPictures = _callers.value.any((it) => it.picture != null);
    if (hasPictures == _hasPictures) return;
    _hasPictures = hasPictures;
    CallPhone.keepScreenOn(isOn: hasPictures);
  }

  /// Builds [context] again when what it [reads] changes.
  T _follow<T>(BuildContext context, T Function(List<Caller> all) reads) =>
      context.select(reads);

  @override
  void initState() {
    super.initState();
    _sources.addListener(_readCallers);
    _watchPictures();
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
    _sources.removeListener(_readCallers);
    _callers.dispose();
    if (_hasPictures) CallPhone.keepScreenOn(isOn: false);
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
    if (!_mayChangeRole(caller)) return watch();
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
          if (caller.isPublisher)
            RowAction(
              label: l10n.callsDemote,
              icon: Icons.visibility_outlined,
              onPressed: () => _call.demote(caller.nick),
            )
          else
            RowAction(
              label: l10n.callsInvite,
              icon: Icons.podcasts_rounded,
              onPressed: () => _call.promote(caller.nick),
            ),
        ],
      ),
    );
  }

  bool _mayChangeRole(Caller caller) =>
      _call.session.state.value.call?.kind == .stream &&
      _call.isPublisher.value &&
      (!caller.isPublisher || caller.isMe || _call.mayDemote);

  @override
  Widget build(BuildContext context) => ValueListenableProvider.value(
    value: _callers,
    child: LayoutBuilder(
      builder: (context, room) {
        final isLow = room.maxHeight < 420 && room.maxWidth > room.maxHeight;
        final controls = Builder(
          builder: (context) =>
              _buildControls(context, isLow ? .vertical : .horizontal),
        );
        final people = Column(
          children: [
            Builder(builder: _buildHeader),
            const SizedBox(height: 8),
            Expanded(child: Builder(builder: _buildPeople)),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: room.maxHeight / 3),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _Problem(_call.sound),
                    _Problem(_call.picture),
                    Builder(builder: _buildViewers),
                  ],
                ),
              ),
            ),
          ],
        );
        return Flex(
          direction: isLow ? .horizontal : .vertical,
          spacing: 12,
          children: [
            Expanded(child: people),
            controls,
          ],
        );
      },
    ),
  );

  Widget _buildHeader(BuildContext context) {
    final isPublisher = _follow(context, (all) => all.last.isPublisher);
    return _Header(
      _call,
      action: isPublisher && CallPhone.canShareScreen
          ? SizedBox.square(
              dimension: kMinInteractiveDimension,
              child: ScreenButton(_call.picture),
            )
          : null,
    );
  }

  Widget _buildControls(BuildContext context, Axis axis) {
    final (:id, :isHandUp, :isPublisher) = _follow(
      context,
      (all) => (
        id: all.last.id,
        isHandUp: all.last.isHandUp,
        isPublisher: all.last.isPublisher,
      ),
    );
    final isRunning = _call.phase.value is CallRunning;
    return CallControls(
      axis: axis,
      sound: isPublisher ? _call.sound : null,
      picture: isPublisher ? _call.picture : null,
      phone: widget.phone,
      isHandUp: isHandUp,
      onRaiseHand: isRunning ? () => _call.raiseHand(isUp: !isHandUp) : null,
      onReact: isRunning ? () => unawaited(_react(id)) : null,
      onLeave: widget.onLeave,
    );
  }

  Widget _buildPeople(BuildContext context) {
    // Nobody hears or sees us now, and we do not know who is still there.
    if (_call.phase.value is CallReturning) {
      return const Center(child: CircularProgressIndicator());
    }
    final isAlone = _follow(
      context,
      (all) => all.any((it) => it.id == _alone && it.picture != null),
    );
    if (isAlone) return _buildTile(_alone!, isAlone: true);
    final shown = _follow(
      context,
      (all) => [
        for (final caller in all)
          if (caller.isPublisher) caller.id,
      ],
    );
    return CallGrid(
      count: shown.length,
      itemBuilder: (_, index) => _buildTile(shown[index]),
    );
  }

  Widget _buildTile(CaseFolded id, {bool isAlone = false}) => Builder(
    key: ValueKey(id),
    builder: (context) {
      final (caller, role) = _follow(context, (all) {
        final caller = all.where((it) => it.id == id).firstOrNull;
        return (caller, caller != null && _mayChangeRole(caller));
      });
      // They have just left, and the grid is about to know.
      if (caller == null) return const SizedBox.expand();
      final Caller(:isMe, :picture, :isScreen) = caller;
      final sendsCamera = isMe && picture != null && !isScreen;
      return ValueListenableBuilder(
        valueListenable: _values.of(Setting.cameraFacing),
        builder: (_, facing, _) => CallTile(
          caller,
          person: _call.session.personOf(caller.nick),
          pictures: widget.pictures,
          reaction: _reactions[id]?.emoji,
          isMirrored: sendsCamera && facing == .front,
          isAlone: isAlone,
          onTap: picture == null && !role ? null : () => _onPerson(caller),
          onSwitchCamera: sendsCamera ? _switchCamera : null,
        ),
      );
    },
  );

  Widget _buildViewers(BuildContext context) {
    final viewers = _follow(
      context,
      (all) => [
        ...all.where((it) => !it.isPublisher && it.isHandUp),
        ...all.where((it) => !it.isPublisher && !it.isHandUp),
      ],
    );
    if (viewers.isEmpty || _call.phase.value is! CallRunning) {
      return const SizedBox.shrink();
    }
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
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
                itemBuilder: (_, index) => _buildViewer(viewers[index]),
              ),
            ),
          ],
        ),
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
      child: _mayChangeRole(viewer)
          ? ActionChip(label: label, onPressed: () => _onPerson(viewer))
          : Chip(label: label),
    );
  }
}

/// Why something the reader turned on is not sent.
class _Problem extends StatelessWidget {
  const new(this.track);

  final OwnTrack track;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: track.now,
    builder: (context, now, _) {
      final l10n = L10n.of(context);
      final text = switch ((now.source, now.state)) {
        (.microphone, .denied) => l10n.callsMicrophoneDenied,
        (.microphone, .failed) => l10n.callsMicrophoneFailed,
        (.microphone, .taken) => l10n.callsMicrophoneTaken,
        (.camera, .denied) => l10n.callsCameraDenied,
        (.camera, .failed) => l10n.callsCameraFailed,
        (.camera, .taken) => l10n.callsCameraTaken,
        (.screen, .failed) => l10n.callsScreenFailed,
        // The reader has just said no.
        (.screen, .denied) => null,
        (.screen, .taken) ||
        (null, _) ||
        (_, .off || .starting || .on || .away) => null,
      };
      return text == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ActionStrip(
                text,
                action: now.state == .denied ? l10n.callsOpenSettings : null,
                onAction: CallPhone.openSettings,
                onDismiss: now.state == .taken ? null : track.forgetProblem,
              ),
            );
    },
  );
}
