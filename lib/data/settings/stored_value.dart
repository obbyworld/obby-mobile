import 'package:flutter/foundation.dart';

/// Something the app remembers, for itself, for each server or for each chat.
///
/// The name on the disk is the name of the enum value, so renaming one forgets
/// what the reader chose.
abstract interface class StoredValue<T extends Object> implements Enum {
  ValueScope get scope;
  ValueKind<T> get kind;
  T get initial;
}

enum ValueScope { app, server, chat }

/// Whose value it is.
@immutable
final class Place {
  const new server(String id) : this._(ValueScope.server, id);
  const new chat(String server, String target)
    : this._(ValueScope.chat, server, target);
  const new _(this.scope, [this.server, this.target]);

  static const app = Place._(ValueScope.app);

  final ValueScope scope;
  final String? server;
  final String? target;

  @override
  bool operator ==(Object other) =>
      other is Place && other.server == server && other.target == target;

  @override
  int get hashCode => Object.hash(server, target);
}

/// How a value is written, and which control changes it.
sealed class ValueKind<T extends Object> {
  const new();

  Object toJson(T value);

  /// Returns null for anything this version cannot use.
  T? fromJson(Object? json);
}

final class Toggle extends ValueKind<bool> {
  const new();

  @override
  Object toJson(bool value) => value;

  @override
  bool? fromJson(Object? json) => json is bool ? json : null;
}

final class Choice<E extends Enum> extends ValueKind<E> {
  const new(this.options);

  final List<E> options;

  @override
  Object toJson(E value) => value.name;

  @override
  E? fromJson(Object? json) =>
      options.where((option) => option.name == json).firstOrNull;
}

/// A number, one of [options] when there are any.
final class Amount extends ValueKind<int> {
  const new([this.options = const []]);

  final List<int> options;

  @override
  Object toJson(int value) => value;

  @override
  int? fromJson(Object? json) =>
      json is int && (options.isEmpty || options.contains(json)) ? json : null;
}

final class Line extends ValueKind<String> {
  const new();

  @override
  Object toJson(String value) => value;

  @override
  String? fromJson(Object? json) => json is String ? json : null;
}

/// A language code, or empty for the language of the phone.
final class Language extends Line {
  const new();
}

/// The path of a sound, or empty for our own.
final class Sound extends Line {
  const new();
}

final class Words extends ValueKind<List<String>> {
  const new();

  @override
  Object toJson(List<String> value) => value;

  @override
  List<String>? fromJson(Object? json) => json is List<Object?>
      ? List.unmodifiable(json.whereType<String>())
      : null;
}

final class Parsed<T extends Object> extends ValueKind<T> {
  const new(this._toJson, this._fromJson);

  final Object Function(T value) _toJson;
  final T? Function(Object? json) _fromJson;

  @override
  Object toJson(T value) => _toJson(value);

  @override
  T? fromJson(Object? json) => _fromJson(json);
}

/// JSON that the feature behind it reads by itself.
final class Json extends ValueKind<List<Object?>> {
  const new();

  @override
  Object toJson(List<Object?> value) => value;

  @override
  List<Object?>? fromJson(Object? json) => json is List<Object?> ? json : null;
}
