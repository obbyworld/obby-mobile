import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';

/// One channel or private chat, or null. Its [value] is always the latest, but
/// listeners do not hear of a new message or of what was read, which in a busy
/// chat changes all the time.
final class LiveTarget extends ChangeNotifier
    implements ValueListenable<TargetSummary?> {
  new(this._value);

  @override
  TargetSummary? get value => _value;
  TargetSummary? _value;

  set value(TargetSummary? next) {
    if (identical(next, _value)) return;
    final isSame = _equality.equals(_factsOf(next), _factsOf(_value));
    _value = next;
    if (!isSame) notifyListeners();
  }

  static const _equality = DeepCollectionEquality();
  static const _ofMessages = {'newest', 'unread', 'mentions', 'read_marker'};

  static Map<String, dynamic>? _factsOf(TargetSummary? target) =>
      target?.toJson()?..removeWhere((name, _) => _ofMessages.contains(name));
}
