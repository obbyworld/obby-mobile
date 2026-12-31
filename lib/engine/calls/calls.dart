import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/engine/calls/spotlight.dart';
import 'package:obby_mobile/engine/session.dart';

/// The one call the reader can be in, whatever the server.
final class Calls {
  new(this._values) {
    phone = CallPhone(this);
  }

  final ValueStore _values;
  late final CallPhone phone;

  /// It stays after it is over, until the reader has seen why.
  ValueListenable<Call?> get current => _current;
  final ValueNotifier<Call?> _current = ValueNotifier(null);

  late final ValueListenable<Spotlight?> spotlight = SpotlightFinder(_current);

  /// The one in [current], unless it is over.
  Call? get running => switch (current.value) {
    final call? when call.phase.value is! CallOver => call,
    _ => null,
  };

  StreamSubscription<void>? _sessionOver;

  /// Whether there is a call to join in [channel] besides [current].
  bool canJoin(Session session, TargetSummary channel) {
    final id = session.fold(channel.name);
    final ClientState(:phase, :caps) = session.state.value;
    final call = current.value;
    return channel.callKind != null &&
        phase == .registered &&
        caps.any((cap) => cap.name == 'obsidianirc/voice') &&
        session.targets.value.any((it) => session.fold(it.name) == id) &&
        (call == null ||
            call.session != session ||
            session.fold(call.channel) != id);
  }

  void join(Session session, String channel) {
    leave();
    _sessionOver = session.events.listen(null, onDone: leave);
    _current.value = Call(session, channel, _values);
  }

  /// Joins again after [CallOver], with the same microphone and camera.
  void rejoin() {
    final before = _current.value!;
    _current.value = Call(
      before.session,
      switch (before.phase.value) {
        CallOver(reason: CallEndChannelRenamed(:final to)) => to,
        _ => before.channel,
      },
      _values,
      sound: before.sound.wish,
      picture: before.picture.wish,
    );
  }

  void leave() {
    unawaited(_sessionOver?.cancel());
    _current.value?.leave();
    _current.value = null;
  }
}
