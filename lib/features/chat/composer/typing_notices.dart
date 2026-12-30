import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';

/// Tells a chat that we write, with the pause that IRCv3 asks for between two
/// notices.
final class TypingNotices {
  new(this._send);

  static const _pause = Duration(seconds: 3);

  final ValueSetter<TypingState> _send;
  Timer? _pausing;
  bool _saysWeType = false;
  bool _hasEnded = false;

  /// Call this for each change of the text.
  void type() {
    _hasEnded = false;
    if (_pausing == null) _say(.active);
  }

  /// Call this when the text is sent or gone.
  void end() {
    if (!_saysWeType) return;
    _hasEnded = true;
    if (_pausing == null) _say(.done);
  }

  void _say(TypingState state) {
    _send(state);
    _saysWeType = state == .active;
    _hasEnded = false;
    _pausing = Timer(_pause, () {
      _pausing = null;
      if (_hasEnded) _say(.done);
    });
  }

  void dispose() => _pausing?.cancel();
}
