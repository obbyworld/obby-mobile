import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/in_order.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/camera_watch.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';
import 'package:obby_mobile/engine/calls/picture_size.dart';
import 'package:obby_mobile/engine/calls/relay_hosts.dart';
import 'package:obby_mobile/engine/calls/speech.dart';
import 'package:obby_mobile/engine/session.dart';

/// How far a call is.
@immutable
sealed class CallPhase {
  const new();
}

final class CallJoining extends CallPhase {
  const new();
}

/// The reader has to agree to who sees our address.
final class CallNeedsConsent extends CallPhase {
  const new(this.relays, {required this.isDirect});

  /// Machines besides the server that would see it.
  final Set<String> relays;

  /// The server has no relay, so it sees the address in our own network.
  final bool isDirect;
}

final class CallRunning extends CallPhase {
  const new();
}

/// The connection was lost. We capture nothing until the call is back, which it
/// tries by itself for [Call.patience].
final class CallReturning extends CallPhase {
  const new();
}

final class CallOver extends CallPhase {
  const new(this.reason);

  /// [CallEndDisconnected] also says that the media server was not reached.
  final CallEnd reason;
}

/// One call, from the tap on join until it is over. It runs on the events of
/// the engine, so it goes on when the app has no window.
final class Call {
  new(
    this.session,
    this.channel,
    this._values, {
    CaptureSource? sound = .microphone,
    CaptureSource? picture,
  }) {
    this.sound = OwnTrack(.RTCRtpMediaTypeAudio, _values, _say, wish: sound);
    this.picture = OwnTrack(.RTCRtpMediaTypeVideo, _values, _say, wish: picture)
      ..now.addListener(_resizePicture);
    _cameraWatch = CameraWatch(this.picture);
    _speech = Speech(this.sound, _say);
    _announce(this.sound);
    _announce(this.picture);
    _events = session.events.listen(_onEvents, onDone: _onDeparture);
    session.departures.addListener(_onDeparture);
    if (_isInChannel) {
      _join();
    } else {
      _startWaiting();
      session.send(CommandJoin(channel: channel));
    }
  }

  /// How long a lost call comes back without a tap.
  static const Duration patience = OwnTrack.patience;

  /// How long one try to come back takes at most. A try that began while the
  /// network was away does not notice that it is back.
  static const _patienceForTry = Duration(seconds: 12);

  /// How often we note that the call runs.
  static const _pulse = Duration(seconds: 5);

  final Session session;
  final String channel;
  final ValueStore _values;

  late final OwnTrack sound;
  late final OwnTrack picture;
  late final Speech _speech;
  late final CameraWatch _cameraWatch;

  ValueListenable<CallPhase> get phase => _phase;
  final ValueNotifier<CallPhase> _phase = ValueNotifier(const CallJoining());

  /// Whether we may talk, which most people in a stream may not.
  ValueListenable<bool> get isPublisher => _isPublisher;
  final ValueNotifier<bool> _isPublisher = ValueNotifier(false);

  /// What each person sends, if they send a picture at all.
  ValueListenable<Map<CaseFolded, Picture>> get pictures => _pictures;
  final ValueNotifier<Map<CaseFolded, Picture>> _pictures = ValueNotifier(
    const {},
  );

  /// Who was in the call before us and has not left since.
  final Set<CaseFolded> _earlier = {};

  /// Who told us that they send no picture now.
  final Set<CaseFolded> _withoutPicture = {};

  late final StreamSubscription<List<ObbyEvent>> _events;
  MediaLink? _link;
  Completer<void>? _consent;
  bool _isHandUp = false;

  /// Until when the connection has to work, or null while it does.
  DateTime? _deadline;
  Timer? _timer;
  Timer? _nextTry;

  /// How often we tried to come back since the call ran for a while. Servers
  /// disconnect whoever keeps sending without a pause.
  int _tries = 0;

  /// Since when the call runs, and when we last saw that it did.
  DateTime? _runsSince;
  DateTime? _lastRan;

  /// Whether what we capture next goes to the others without a tap.
  bool _comesBack = false;

  /// Changes whenever the connection ends, so that the work for it stops.
  Object _round = Object();
  Future<void> _steps = Future.value();

  void leave() => _end(const CallEndLeft());

  void _onDeparture() => _end(const CallEndQuit());

  /// The reader agreed to what [CallNeedsConsent] asked.
  void consent() {
    if (_phase.value case CallNeedsConsent(:final relays, :final isDirect)) {
      final accepted = _values.of(Setting.callRelays, server: session.server);
      accepted.value = [...accepted.value, ...relays];
      if (isDirect) {
        _values.of(Setting.allowsDirectCalls, server: session.server).value =
            true;
      }
      _phase.value = const CallJoining();
      _consent!.complete();
    }
  }

  void raiseHand({required bool isUp}) {
    _isHandUp = isUp;
    _say(VoiceSignalHand(state: isUp ? .on : .off));
  }

  void react(String emoji) => _say(VoiceSignalReact(emoji: emoji));
  void promote(String nick) => _say(VoiceSignalPromote(target: nick));
  void demote(String nick) => _say(VoiceSignalDemote(target: nick));

  /// The server lets only one person demote others: of those who may talk, the
  /// one who joined first.
  bool get mayDemote {
    final people = session.state.value.call?.participants ?? const {};
    return isPublisher.value &&
        !_earlier.any((id) => people[id]?.role == .publisher);
  }

  void _say(VoiceSignal signal) =>
      session.send(CommandSendVoiceSignal(channel: channel, signal: signal));

  void _join() {
    _startWaiting();
    _say(const VoiceSignalJoin());
  }

  bool get _isInChannel =>
      session.targets.value.any((target) => _isHere(target.name));

  void _startWaiting({DateTime? from}) {
    if (_deadline != null) return;
    final now = clock.now();
    _timer?.cancel();
    final deadline = _deadline = (from ?? _lastRan ?? now).add(patience);
    _timer = Timer(deadline.difference(now), _giveUp);
  }

  void _stopWaiting() {
    _deadline = null;
    _timer?.cancel();
  }

  void _giveUp() => _end(
    _lastRan == null ? const CallEndUnanswered() : const CallEndDisconnected(),
  );

  /// Ends the call when its time is up. The clock of the timers stands still
  /// while the phone sleeps.
  bool _isTooLate() {
    final isLate = clock.now().isAfter(_deadline!);
    if (isLate) _giveUp();
    return isLate;
  }

  void _onEvents(List<ObbyEvent> events) {
    for (final event in events) {
      switch (event) {
        case ObbyEventVoice(channel: final where, :final signal)
            when _isHere(where):
          _onSignal(signal);
        case ObbyEventCallOfferNeeded(channel: final where) when _isHere(where):
          _inTurn((link) => link.offer());
        case ObbyEventCallEnded(channel: final where, :final reason)
            when _isHere(where):
          _onEnded(reason);
        case ObbyEventModelChanged(
              change: ModelChangeChannelJoined(channel: final where),
            )
            when _isHere(where):
          _onChannelJoined();
        case ObbyEventModelChanged(
              change: ModelChangeChannelParted(
                channel: final where,
                why: PartedRefused(),
              ),
            )
            when _isHere(where):
          _end(const CallEndNotInChannel());
        case ObbyEventCapabilitiesAcknowledged() ||
            ObbyEventRegistered() ||
            ObbyEventCaughtUp() ||
            ObbyEventIsupportToken() ||
            ObbyEventLoggedIn() ||
            ObbyEventLoggedOut() ||
            ObbyEventLoginStep() ||
            ObbyEventSaslFailed() ||
            ObbyEventAccount() ||
            ObbyEventTwoFactor() ||
            ObbyEventPersistenceChanged() ||
            ObbyEventBouncerNetworkChanged() ||
            ObbyEventBouncerNetworkRemoved() ||
            ObbyEventStsPolicy() ||
            ObbyEventNickInUse() ||
            ObbyEventModelChanged() ||
            ObbyEventLinkDead() ||
            ObbyEventReconnectAfter() ||
            ObbyEventAllowedCommandsChanged() ||
            ObbyEventBotsChanged() ||
            ObbyEventAuthToken() ||
            ObbyEventServicesChanged() ||
            ObbyEventPushRegistered() ||
            ObbyEventPushUnregistered() ||
            ObbyEventVoice() ||
            ObbyEventCallOfferNeeded() ||
            ObbyEventCallEnded() ||
            ObbyEventEncryptionChanged() ||
            ObbyEventKeysChanged() ||
            ObbyEventKeysRejected() ||
            ObbyEventMessageWithheld() ||
            ObbyEventTypingChanged() ||
            ObbyEventPresenceChanged() ||
            ObbyEventServerReply() ||
            ObbyEventSendConfirmed() ||
            ObbyEventSendFailed() ||
            ObbyEventHistoryPage() ||
            ObbyEventHistoryFailed() ||
            ObbyEventHistoryGap() ||
            ObbyEventMasksListed() ||
            ObbyEventChannelsListed() ||
            ObbyEventChannelListFailed() ||
            ObbyEventMessageOfTheDay() ||
            ObbyEventInviteLinks() ||
            ObbyEventNamedModesOffered() ||
            ObbyEventInvited() ||
            ObbyEventCommandRefused() ||
            ObbyEventLineRefused() ||
            ObbyEventRawLine() ||
            ObbyEventTagMessage() ||
            ObbyEventEventsLost():
      }
    }
  }

  void _onChannelJoined() {
    switch (_phase.value) {
      case CallReturning():
        _return();
      case CallJoining():
        _join();
      case CallNeedsConsent() || CallRunning() || CallOver():
    }
  }

  bool _isHere(String where) => session.fold(where) == session.fold(channel);

  bool _isMe(String nick) =>
      session.fold(nick) == session.fold(session.state.value.me.nick);

  void _onSignal(VoiceSignal signal) {
    switch (signal) {
      case VoiceSignalJoined(:final turn, :final role, :final members):
        _earlier
          ..clear()
          ..addAll(members.map(session.fold));
        _setPublisher(role != .viewer, mayCapture: true);
        final round = _round;
        _steps = inOrder(_steps, () => _open(turn, round));
      case VoiceSignalOffer():
        _inTurn((link) => link.answer(signal));
      case VoiceSignalAnswer():
        _inTurn((link) => link.accept(signal));
      case VoiceSignalIce():
        _inTurn((link) => link.addCandidate(signal));
      case VoiceSignalRole(:final member, :final role):
        // Whoever may talk now still has to turn the microphone on.
        if (_isMe(member)) _setPublisher(role == .publisher, mayCapture: false);
      case VoiceSignalPresence():
        _onPresence(signal);
      case VoiceSignalJoin() ||
          VoiceSignalLeave() ||
          VoiceSignalMic() ||
          VoiceSignalVideo() ||
          VoiceSignalScreen() ||
          VoiceSignalHand() ||
          VoiceSignalDeaf() ||
          VoiceSignalSpeaking() ||
          VoiceSignalSilent() ||
          VoiceSignalReact() ||
          VoiceSignalPromote() ||
          VoiceSignalDemote() ||
          VoiceSignalError():
    }
  }

  void _onPresence(VoiceSignalPresence presence) {
    final member = session.fold(presence.member);
    if (presence.state case .joined || .left) _earlier.remove(member);
    switch ((presence.state, presence.kind)) {
      case (.on, .video || .screen) || (.joined || .left, _):
        _withoutPicture.remove(member);
      case (.off, .video || .screen):
        _withoutPicture.add(member);
      case (.on || .off || .speaking || .silent || .unknown, _):
        return;
    }
    _resizePicture();
  }

  void _resizePicture() {
    final (:source, :state, stream: _) = picture.now.value;
    if (state != .on) return;
    final others = _pictures.value.keys.where(
      (member) => !_withoutPicture.contains(member),
    );
    final size = pictureSizeFor(others.length + 1, isScreen: source == .screen);
    _inTurn((link) => link.resizePicture(size));
  }

  void _setPublisher(bool isPublisher, {required bool mayCapture}) {
    _isPublisher.value = isPublisher;
    if (!isPublisher || !mayCapture) sound.wish = picture.wish = null;
    _capture();
  }

  /// Captures only while it reaches the others.
  void _capture() => sound.link = picture.link =
      _isPublisher.value && _phase.value is CallRunning ? _link : null;

  Future<void> _open(TurnCredentials? relay, Object round) async {
    if (round != _round || !await _hasConsent(relay, round)) return;
    try {
      final link = await MediaLink.open(relay);
      if (round != _round) return await link.close();
      _link = link
        ..onSignal = _say
        ..onConnected = _onConnected
        ..onLost = _return
        ..onPictures = _onPictures;
    } on Object catch (error) {
      if (!isMediaFailure(error)) rethrow;
      return _end(const CallEndDisconnected());
    }
    if (_isHandUp) raiseHand(isUp: true);
  }

  Future<bool> _hasConsent(TurnCredentials? relay, Object round) async {
    final server = session.server;
    final unknown = unknownRelays(
      relay?.urls ?? const [],
      host: _values.of(Setting.host, server: server).value,
      address: session.address,
      accepted: _values.of(Setting.callRelays, server: server).value,
    );
    final isDirect =
        !MediaLink.hasRelay(relay) &&
        !_values.of(Setting.allowsDirectCalls, server: server).value;
    if (unknown.isEmpty && !isDirect) return true;
    _stopWaiting();
    _nextTry?.cancel();
    final answer = _consent = Completer();
    _phase.value = CallNeedsConsent(unknown, isDirect: isDirect);
    await answer.future;
    if (round != _round) return false;
    _startWaiting(from: clock.now());
    return true;
  }

  /// Does what the engine asks one after the other, as it needs that.
  void _inTurn(Future<void> Function(MediaLink link) step) {
    final round = _round;
    _steps = inOrder(_steps, () async {
      final link = _link;
      if (round != _round || link == null) return;
      try {
        await step(link);
      } on Object catch (error) {
        if (!isMediaFailure(error)) rethrow;
        if (round == _round) _return();
      }
    });
  }

  void _onConnected() {
    if (_phase.value is CallRunning || _isTooLate()) return;
    _stopWaiting();
    _comesBack =
        _lastRan != null && (sound.wish != null || picture.wish != null);
    _runsSince = _lastRan = clock.now();
    _nextTry?.cancel();
    _timer = Timer.periodic(_pulse, (_) => _onPulse());
    _phase.value = const CallRunning();
    _capture();
  }

  void _onPulse() {
    final now = clock.now();
    if (now.difference(_lastRan!) > patience) return _stop();
    _lastRan = now;
    if (now.difference(_runsSince!) > patience) _tries = 0;
  }

  /// Plays a sound when [track] goes to the others again without a tap.
  void _announce(OwnTrack track) {
    var wasTaken = false;
    track.now.addListener(() {
      switch (track.now.value.state) {
        case .taken || .away:
          wasTaken = true;
        case .starting:
          break;
        case .on:
          if (_comesBack || wasTaken) CallPhone.playReturn();
          _comesBack = wasTaken = false;
        case .off || .denied || .failed:
          wasTaken = false;
      }
    });
  }

  void _onPictures(Map<String, Picture> found) {
    _pictures.value = {
      for (final MapEntry(key: member, value: picture) in found.entries)
        session.fold(member): picture,
    };
    _resizePicture();
  }

  void _onEnded(CallEnd reason) {
    switch (reason) {
      // We know, and it may be the call before this one.
      case CallEndLeft():
        break;
      case CallEndDisconnected():
        _stop();
      // The media server drops those whose connection to it breaks. It knows us
      // only by the nick that we joined with.
      case CallEndRemoved() || CallEndNickChanged():
        _return();
      case CallEndParted() ||
          CallEndKicked() ||
          CallEndQuit() ||
          CallEndChannelRenamed() ||
          CallEndRefused() ||
          CallEndUnanswered() ||
          CallEndNotInChannel() ||
          CallEndUnsupported() ||
          CallEndTakenOver():
        _end(reason);
    }
  }

  /// Joins once more, which also leaves the call that broke.
  void _return() {
    _stop();
    if (_phase.value is! CallReturning) return;
    final pause = Duration(seconds: _tries == 0 ? 0 : 1 << (_tries - 1));
    _tries++;
    _nextTry = Timer(pause, () {
      _join();
      _nextTry = Timer(_patienceForTry, _return);
    });
  }

  /// Captures and sends nothing from now on, until the call is back.
  void _stop() {
    _startWaiting();
    if (_isTooLate()) return;
    _phase.value = const CallReturning();
    _hangUp();
  }

  void _end(CallEnd reason) {
    if (_phase.value is CallOver) return;
    _hangUp();
    _stopWaiting();
    _speech.stop();
    _cameraWatch.stop();
    unawaited(_events.cancel());
    session.departures.removeListener(_onDeparture);
    _say(const VoiceSignalLeave());
    _phase.value = CallOver(reason);
  }

  void _hangUp() {
    _round = Object();
    _comesBack = false;
    _nextTry?.cancel();
    sound.link = picture.link = null;
    unawaited(_link?.close());
    _link = null;
    _pictures.value = const {};
    _withoutPicture.clear();
    if (_consent case final waiting? when !waiting.isCompleted) {
      waiting.complete();
    }
  }
}
