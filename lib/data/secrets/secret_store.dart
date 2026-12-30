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
}

@immutable
final class SecretId {
  const new(this.server, this.kind, [this.owner]);

  final String server;
  final SecretKind kind;

  /// The channel or the account it belongs to, when a server has several.
  final String? owner;

  String get _name => jsonEncode([server, kind.name, ?owner]);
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
    if (value == null) throw const SecretException(.lost);
    return Secret(value);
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
    final isKnown = (await _names()).contains(id._name);
    var isSaved = false;
    try {
      await _changeNames((names) => names.add(id._name));
      await _ask(_keyStore.write(key: id._name, value: secret.reveal()));
      isSaved = true;
    } finally {
      if (!isSaved && !isKnown) {
        _setNames(_savedNames!..remove(id._name));
        unawaited(_file.save());
      }
    }
  }

  /// Does nothing when there is no secret under [from].
  Future<void> rename(SecretId from, SecretId to) async {
    final secret = await read(from);
    if (secret == null) return;
    await save(to, secret, replaceLost: true);
    await delete(from);
  }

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
