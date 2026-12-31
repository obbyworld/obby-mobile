import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/settings/json_file.dart';

enum SecretKind {
  serverPassword,
  accountPassword,
  operPassword,
  oauthToken,
  clientCertificate,
  channelKey,
  encryptionKeys,
  pushAddresses,
}

@immutable
final class SecretId {
  const new(this.server, this.kind, {this.address, this.chat});

  final String server;
  final SecretKind kind;

  /// The only address that may hear it.
  final String? address;

  /// The channel it opens.
  final String? chat;

  String get _name => jsonEncode([server, kind.name, ?address, ?chat]);
}

enum SecretProblem {
  /// We saved it and the key store no longer has it. Say so and ask, since a
  /// new encryption identity looks like an attack to every contact.
  lost,

  /// The key store does not answer, as before the phone is first unlocked, or
  /// the disk is full. Try again later.
  unavailable,
}

final class SecretException implements Exception {
  const new(this.problem);

  final SecretProblem problem;

  @override
  String toString() => 'SecretException(${problem.name})';
}

/// Keeps secrets in the key store of the phone, and their names in a file, so
/// that we can tell a lost secret from one we never had.
final class SecretStore {
  new _(this._file);

  /// Opens the store. A key store outlives the app on iOS, so a fresh install
  /// first deletes what an earlier one left.
  static Future<SecretStore> open(
    File names, {
    required bool isFreshInstall,
  }) async {
    final store = SecretStore._(JsonFile.open(names));
    if (store._savedNames == null &&
        isFreshInstall &&
        store._file.damaged == null) {
      store._file.content[_leftovers] = true;
      await store._saveFile();
    }
    return store;
  }

  /// In the file from a fresh install until the old secrets are deleted.
  static const _leftovers = 'leftovers';

  static const _keyStore = FlutterSecureStorage(
    aOptions: _android,
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  // The default erases every secret when one of them cannot be read.
  static const _android = AndroidOptions(resetOnError: false);

  final JsonFile _file;

  /// Returns null for a secret we never saved, and throws a [SecretException]
  /// when we cannot tell it.
  Future<Secret?> read(SecretId id) async {
    if (!(await _names()).contains(id._name)) return null;
    final value = await _ask(_keyStore.read(key: id._name));
    if (value != null) return Secret(value);
    // It never got there, or is still on its way.
    if (_unsaved.contains(id._name)) return null;
    throw const SecretException(.lost);
  }

  /// Throws a [SecretException] when there is a secret we cannot read. The
  /// reader can agree to replace a lost one.
  Future<void> save(
    SecretId id,
    Secret secret, {
    bool replaceLost = false,
  }) async {
    try {
      await read(id);
    } on SecretException catch (error) {
      if (error.problem != .lost || !replaceLost) rethrow;
    }
    // The name goes first, so the file never lacks one that is in the store.
    final names = await _names();
    final isSaved = names.contains(id._name) && !_unsaved.contains(id._name);
    if (!isSaved) _unsaved = {..._unsaved, id._name};
    await _changeNames((names) => names.add(id._name));
    await _ask(_keyStore.write(key: id._name, value: secret.reveal()));
    if (isSaved) return;
    _unsaved = _unsaved.difference({id._name});
    await _file.save();
  }

  /// Does nothing when there is no secret under [from].
  Future<void> rename(SecretId from, SecretId to) async {
    final secret = await read(from);
    if (secret == null) return;
    await save(to, secret, replaceLost: true);
    await delete(from);
  }

  /// Whether [server] has any secret for [address].
  Future<bool> hasAny(String server, {required String address}) async =>
      (await _namesAt(server, address)).isNotEmpty;

  /// Gives another address the secrets of [server], which the reader has to
  /// agree to. Those we lost stay lost.
  Future<void> move(
    String server, {
    required String from,
    required String to,
  }) async {
    for (final (kind, chat) in await _namesAt(server, from)) {
      SecretId at(String address) =>
          SecretId(server, kind, address: address, chat: chat);
      try {
        await rename(at(from), at(to));
      } on SecretException catch (error) {
        if (error.problem != .lost) rethrow;
      }
    }
  }

  Future<List<(SecretKind, String?)>> _namesAt(
    String server,
    String address,
  ) async => [
    for (final name in await _names())
      if (jsonDecode(name)
          case [
            final String id,
            final String kind,
            final String place,
            ...final rest,
          ]
          when id == server && place == address)
        (SecretKind.values.byName(kind), rest.firstOrNull as String?),
  ];

  Future<void> delete(SecretId id) => _delete((name) => name == id._name);

  Future<void> forgetServer(String id) =>
      _delete((name) => name.startsWith('[${jsonEncode(id)},'));

  /// Deletes every secret, which the reader has to agree to. When Android lost
  /// the key that all of them are encrypted with, nothing else helps.
  Future<void> startOver() => _ask(
    _keyStore.deleteAll(aOptions: _android.copyWith(resetOnError: true)),
  );

  Future<void> _delete(bool Function(String name) isChosen) async {
    for (final name in (await _names()).where(isChosen).toList()) {
      await _ask(_keyStore.delete(key: name));
      await _changeNames((names) => names.remove(name));
    }
  }

  /// The names of those that the key store did not take yet.
  Set<String> get _unsaved => switch (_file.content['unsaved']) {
    final List<Object?> names => names.whereType<String>().toSet(),
    _ => const {},
  };
  set _unsaved(Set<String> names) => _file.content['unsaved'] = [...names];

  Set<String>? get _savedNames => switch (_file.content['names']) {
    final List<Object?> names => names.whereType<String>().toSet(),
    _ => null,
  };

  /// The names of all secrets. Without a list we have to ask the key store,
  /// which may refuse, so we try until it worked once.
  Future<Set<String>> _names() async =>
      _savedNames ?? await (_finding ??= _findNames());

  Future<Set<String>>? _finding;

  Future<Set<String>> _findNames() async {
    try {
      final hasLeftovers = _file.content[_leftovers] == true;
      if (hasLeftovers) await _ask(_keyStore.deleteAll());
      final names = hasLeftovers
          ? <String>{}
          : (await _ask(_keyStore.readAll())).keys.toSet();
      _file.content.remove(_leftovers);
      _setNames(names);
      await _saveFile();
      return names;
    } finally {
      _finding = null;
    }
  }

  static Future<T> _ask<T>(Future<T> answer) async {
    try {
      return await answer;
    } on PlatformException {
      throw const SecretException(.unavailable);
    }
  }

  /// Starts from the names of this moment, since two calls can overlap.
  Future<void> _changeNames(void Function(Set<String> names) change) async {
    final names = _savedNames!;
    change(names);
    _setNames(names);
    await _saveFile();
  }

  void _setNames(Set<String> names) => _file.content['names'] = [...names];

  Future<void> _saveFile() async {
    await _file.save();
    if (_file.failure.value != null) throw const SecretException(.unavailable);
  }
}
