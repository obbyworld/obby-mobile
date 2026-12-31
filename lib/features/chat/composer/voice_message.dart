import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/media/voice_recording.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/outbox.dart';

enum VoiceProblem { notAllowed, failed, tooLong, encrypted, noRoom }

/// Records the voice messages of one chat. Whatever ends a recording, it goes
/// into the draft, unless the reader discards it.
final class VoiceMessage extends ChangeNotifier {
  new(
    this._outbox,
    this._calls, {
    required this.chat,
    required this._onSound,
    required this._onProblem,
  }) {
    _calls.current.addListener(_onCall);
  }

  static const longest = Duration(minutes: 5);

  /// Who lets go before that has tapped.
  static const _tap = Duration(seconds: 1);

  final Outbox _outbox;
  final Calls _calls;

  /// It changes when the channel or the person gets a new name.
  String chat;

  /// Nothing else may play while we record.
  final VoidCallback _onSound;
  final ValueChanged<VoiceProblem> _onProblem;

  /// It is over when the disk had no room for it, and waits for [finish].
  VoiceRecording? get recording => _recording;
  VoiceRecording? _recording;

  /// Whether it ends when the reader lets go of the button.
  bool get isHeld => _isHeld;
  bool _isHeld = false;

  /// Whether the reader still wants the recording that is about to start.
  bool _isWanted = false;

  /// Whether one is about to start, which can take long.
  bool _isStarting = false;
  bool _isSaving = false;

  Future<void> start({required bool isHeld}) async {
    if (_isWanted || _isSaving || _calls.running != null) return;
    _isWanted = true;
    _isHeld = isHeld;
    _onSound();
    // The one that the reader no longer wanted is wanted again.
    if (_isStarting) return;
    _isStarting = true;
    final VoiceRecording? recording;
    try {
      recording = await VoiceRecording.start();
    } on PlatformException {
      return _fail(.failed);
    } finally {
      _isStarting = false;
    }
    if (recording == null) return _fail(.notAllowed);
    if (!_isWanted) return await recording.stop();
    _recording = recording..addListener(_measure);
    // A recording ends when the screen turns off.
    CallPhone.keepScreenOn(isOn: true);
    unawaited(recording.ended.then((_) => _finish(recording)));
    unawaited(_askHost(recording));
    notifyListeners();
  }

  void _fail(VoiceProblem problem) {
    if (!_isWanted) return;
    _isWanted = _isHeld = false;
    _onProblem(problem);
  }

  /// The reader learns that the host takes none before they have said it all.
  Future<void> _askHost(VoiceRecording recording) async {
    final problem = await _outbox.checkEnding(VoiceRecording.ending);
    if (problem != null) await _finish(recording);
  }

  void _measure() {
    if (_recording!.length < longest) return;
    unawaited(finish());
    _onProblem(.tooLong);
  }

  void _onCall() {
    if (_calls.current.value != null) unawaited(finish());
  }

  /// It goes on without the finger.
  void lock() {
    if (!_isHeld) return;
    _isHeld = false;
    notifyListeners();
  }

  /// The reader lets go of the button.
  void release() {
    if (!_isHeld) return;
    (_recording?.length ?? .zero) < _tap ? lock() : unawaited(finish());
  }

  Future<void> discard() async => await _take()?.stop();

  /// Deletes it, since the chat no longer takes files.
  void refuse() {
    if (!_isWanted) return;
    unawaited(discard());
    _onProblem(.encrypted);
  }

  Future<void> finish() => _finish(_recording);

  Future<void> _finish(VoiceRecording? recording) async {
    if (recording != _recording) return;
    final taken = _take();
    if (taken == null) return;
    final ReceivedFile? sound;
    _isSaving = true;
    try {
      sound = await taken.save();
    } on FileSystemException {
      if (!hasListeners) return;
      _recording = taken;
      _isWanted = true;
      notifyListeners();
      return _onProblem(.noRoom);
    } finally {
      _isSaving = false;
    }
    if (sound == null) return _onProblem(.failed);
    await _outbox.attach(chat, [sound]);
  }

  VoiceRecording? _take() {
    final recording = _recording;
    _recording = null;
    _isWanted = _isHeld = false;
    if (recording == null) return null;
    recording.removeListener(_measure);
    CallPhone.keepScreenOn(isOn: false);
    notifyListeners();
    return recording;
  }

  @override
  void dispose() {
    _calls.current.removeListener(_onCall);
    unawaited(finish());
    super.dispose();
  }
}
