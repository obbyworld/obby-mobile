import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/settings/json_file.dart';
import 'package:obby_mobile/data/settings/stored_value.dart';

/// Keeps every `Setting` and `AppMemory`.
///
/// What this version cannot use reads as the initial value and stays in the
/// file until the reader picks something else.
final class ValueStore {
  new open(File file) : this._(JsonFile.open(file));

  new _(this.file);

  final JsonFile file;
  final Map<(StoredValue<Object>, Place), _Stored<Object>> _values = {};

  /// Read, change and listen to a value here. Changes are saved.
  ValueNotifier<T> of<T extends Object>(
    StoredValue<T> value, [
    Place place = Place.app,
  ]) {
    if (value.scope != place.scope) {
      throw ArgumentError.value(place.scope, value.name, 'has another scope');
    }
    final stored = _values.putIfAbsent(
      (value, place),
      () => _Stored<T>(
        value.kind.fromJson(_follow(_pathOf(place))?[value.name]),
        value.initial,
        save: (changed) {
          _create(_pathOf(place))[value.name] = value.kind.toJson(changed);
          unawaited(file.save());
        },
      ),
    );
    return stored as ValueNotifier<T>;
  }

  /// Removes all we know about a server and its chats.
  void forgetServer(String id) {
    _follow(['servers'])?.remove(id);
    for (final MapEntry(key: (_, place), value: stored) in _values.entries) {
      if (place.server == id) stored.reset();
    }
    unawaited(file.save());
  }

  static List<String> _pathOf(Place place) => switch (place.scope) {
    ValueScope.app => ['app'],
    ValueScope.server => ['servers', place.server!, 'values'],
    ValueScope.chat => ['servers', place.server!, 'chats', place.target!],
  };

  Map<String, Object?>? _follow(List<String> path) {
    Map<String, Object?>? node = file.content;
    for (final step in path) {
      final next = node?[step];
      node = next is Map<String, Object?> ? next : null;
    }
    return node;
  }

  Map<String, Object?> _create(List<String> path) {
    var node = file.content;
    for (final step in path) {
      final next = node[step];
      node = next is Map<String, Object?>
          ? next
          : node[step] = <String, Object?>{};
    }
    return node;
  }
}

class _Stored<T extends Object> extends ValueNotifier<T> {
  new(T? saved, this._initial, {required this._save})
    : super(saved ?? _initial);

  final T _initial;
  final void Function(T changed) _save;

  @override
  set value(T changed) {
    _save(changed);
    super.value = changed;
  }

  void reset() => super.value = _initial;
}
