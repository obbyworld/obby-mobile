import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/json_file.dart';
import 'package:obby_mobile/data/settings/setting.dart';

typedef _Owner = ({String? server, CaseFolded? chat});

/// Keeps the value of every [Setting].
///
/// What this version cannot use reads as the initial value and stays in the
/// file until the reader picks something else.
final class ValueStore {
  new open(File file) : file = JsonFile.open(file);

  final JsonFile file;
  final Map<(Setting<Object>, _Owner), _Value<Object>> _values = {};

  /// Read, change and listen to a value here. Changes are saved.
  ValueNotifier<T> of<T extends Object>(
    Setting<T> setting, {
    String? server,
    CaseFolded? chat,
  }) {
    final isInScope = switch (setting.scope) {
      SettingScope.app => server == null && chat == null,
      SettingScope.server ||
      SettingScope.link => server != null && chat == null,
      SettingScope.chat => server != null && chat != null,
    };
    if (!isInScope) {
      throw ArgumentError.value(setting.scope, setting.name, 'needs its owner');
    }
    final owner = (
      server: setting.scope == .link ? linkOwner(server!) : server,
      chat: chat,
    );
    final value = _values.putIfAbsent((
      setting,
      owner,
    ), () => setting.typed(<S extends Object>(own) => _open<S>(own, owner)));
    return value as ValueNotifier<T>;
  }

  _Value<T> _open<T extends Object>(Setting<T> setting, _Owner owner) {
    final path = _pathOf(owner);
    return _Value(
      load: () =>
          setting.fromJson(_follow(path)?[setting.name]) ?? setting.initial,
      save: (changed) {
        // What cannot be written has to fail before it is in the content.
        final json = jsonDecode(
          jsonEncode(changed is Enum ? changed.name : changed),
        );
        _create(path)[setting.name] = json;
        unawaited(file.save());
      },
    );
  }

  /// Whose address and login a server uses: those of its bouncer, or its own.
  String linkOwner(String server) =>
      switch (of(Setting.bouncer, server: server).value) {
        '' => server,
        final bouncer => bouncer,
      };

  /// Every server that has a value, on the list or not.
  Iterable<String> get servers => [
    ...?_follow(['servers'])?.keys,
  ];

  /// The chats of a server that have a value.
  Iterable<CaseFolded> chatsOf(String server) => [
    ...?_follow(['servers', server, 'chats'])?.keys,
  ];

  /// Lets a chat keep its values under a new name. When that name already has
  /// values, both stay as they are.
  void renameChat(String server, CaseFolded from, CaseFolded to) {
    final chats = _follow(['servers', server, 'chats']);
    if (chats == null || chats.containsKey(to) || !chats.containsKey(from)) {
      return;
    }
    chats[to] = chats.remove(from);
    _reload((_, owner) => owner.server == server);
    unawaited(file.save());
  }

  /// Removes all we know about a chat. That the reader closed it still holds
  /// until the app ends.
  void forgetChat(String server, CaseFolded chat) {
    _follow(['servers', server, 'chats'])?.remove(chat);
    _reload(
      (setting, owner) =>
          owner == (server: server, chat: chat) && setting != .closedAtMs,
    );
    unawaited(file.save());
  }

  /// Removes all we know about a server and its chats.
  Future<void> forgetServer(String id) async {
    of(Setting.servers).value = [
      for (final server in of(Setting.servers).value)
        if (server != id) server,
    ];
    if (of(Setting.openServer).value == id) of(Setting.openServer).value = '';
    _follow(['servers'])?.remove(id);
    _reload((_, owner) => owner.server == id);
    await file.save();
    await file.deleteDamaged();
  }

  void _reload(bool Function(Setting<Object> setting, _Owner owner) isChanged) {
    for (final MapEntry(key: (setting, owner), :value)
        in _values.entries.toList()) {
      if (isChanged(setting, owner)) value.reload();
    }
  }

  static List<String> _pathOf(_Owner owner) => switch (owner) {
    (server: null, chat: _) => ['app'],
    (:final server?, chat: null) => ['servers', server, 'values'],
    (:final server?, :final chat?) => ['servers', server, 'chats', chat],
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

class _Value<T extends Object> extends ValueNotifier<T> {
  new({required this._load, required this._save}) : super(_load());

  final T Function() _load;
  final void Function(T changed) _save;

  @override
  set value(T changed) {
    if (const DeepCollectionEquality().equals(changed, value)) return;
    _save(changed);
    super.value = changed;
  }

  void reload() => super.value = _load();
}
