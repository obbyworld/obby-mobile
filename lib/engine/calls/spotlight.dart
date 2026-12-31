import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';

/// The one picture that stands for a call where only one fits.
typedef Spotlight = ({CaseFolded id, Picture picture, bool isScreen});

extension SentPicture on VoiceParticipant {
  /// Some servers do not say that a picture is on.
  bool get sendsPicture =>
      video == .on || screen == .on || video == null && screen == null;
}

/// Follows the call in [_current], to a shared screen first and then to whoever
/// spoke last. It is null while nobody sends a picture, and stays while a lost
/// call comes back, since the small window would else close.
final class SpotlightFinder extends ValueNotifier<Spotlight?> {
  new(this._current) : super(null) {
    _current.addListener(_follow);
    _follow();
  }

  final ValueListenable<Call?> _current;
  Call? _call;
  bool _wasLost = false;

  void _follow() {
    if (_call case final before?) _changesOf(before).removeListener(_find);
    _call = _current.value;
    if (_call case final call?) _changesOf(call).addListener(_find);
    _find();
  }

  Listenable _changesOf(Call call) =>
      Listenable.merge([call.phase, call.pictures, call.session.state]);

  void _find() {
    final phase = _call?.phase.value;
    if (phase is CallReturning) {
      _wasLost = true;
      return;
    }
    final people = _call?.session.state.value.call?.participants ?? const {};
    final senders = [
      if (phase is CallRunning)
        for (final MapEntry(key: id, value: picture)
            in _call!.pictures.value.entries)
          if (people[id] case final person? when person.sendsPicture)
            (id: id, picture: picture, isScreen: person.screen == .on),
    ];
    // The new picture of the same person comes a moment after the call.
    final isComing =
        _wasLost &&
        phase is CallRunning &&
        (people[value?.id]?.sendsPicture ?? false);
    if (senders.isEmpty && isComing) return;
    _wasLost = false;
    value =
        senders.where((it) => it.isScreen).firstOrNull ??
        senders.where((it) => people[it.id]!.speaking == .on).firstOrNull ??
        senders.where((it) => it.id == value?.id).firstOrNull ??
        senders.firstOrNull;
  }
}
