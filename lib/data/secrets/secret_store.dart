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
  const new(this.server, this.kind, [this.channel]);

  final String server;
  final SecretKind kind;
  final String? channel;

  String get _name => jsonEncode([server, kind.name, ?channel]);
}

sealed class SecretRead {
  const new();
}

final class SecretFound extends SecretRead {
  const new(this.secret);

  final Secret secret;
}

/// We never saved this one.
final class SecretAbsent extends SecretRead {
  const new();
}

/// The phone was not unlocked since it started. Try again later.
final class SecretLocked extends SecretRead {
  const new();
}

/// We saved it and the key store does not give it back. Say so and ask, since
/// a new encryption identity looks like an attack to every contact.
final class SecretLost extends SecretRead {
  const new();
}

final class SecretNotReplaced implements Exception {
  const new();
}

/// Keeps secrets in the key store of the phone, and their names in a file, so
/// that we can tell a lost secret from one we never had.
final class SecretStore {
  new _(this._file) : _names = _savedNames(_file)?.toSet() ?? {};

  /// Opens the store. A key store outlives the app on iOS, so a fresh install
  /// first deletes what an earlier one left.
  static Future<SecretStore> open(
    File names, {
    required bool isFreshInstall,
  }) async {
    final file = JsonFile.open(names);
    final store = SecretStore._(file);
    if (_savedNames(file) != null) return store;
    try {
      if (isFreshInstall && file.damaged == null) {
        await _keyStore.deleteAll();
      } else {
        store._names.addAll((await _keyStore.readAll()).keys);
      }
      await store._saveNames();
    } on PlatformException {
      // Every read reports this by itself, and the next start tries again.
    }
    return store;
  }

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

  static const _interactionNotAllowed = -25308;

  final JsonFile _file;
  final Set<String> _names;

  Future<SecretRead> read(SecretId id) async {
    try {
      final value = await _keyStore.read(key: id._name);
      if (value != null) return SecretFound(Secret(value));
      return _names.contains(id._name)
          ? const SecretLost()
          : const SecretAbsent();
    } on PlatformException catch (error) {
      return error.details == _interactionNotAllowed
          ? const SecretLocked()
          : const SecretLost();
    }
  }

  /// Throws [SecretNotReplaced] when there is a secret we cannot read, unless
  /// the reader agreed to [replaceLost].
  Future<void> save(
    SecretId id,
    Secret secret, {
    bool replaceLost = false,
  }) async {
    switch (await read(id)) {
      case SecretLost() when !replaceLost:
      case SecretLocked():
        throw const SecretNotReplaced();
      case SecretLost() || SecretFound() || SecretAbsent():
    }
    // The name goes first, so the file never lacks one that is in the store.
    final isNew = _names.add(id._name);
    var isSaved = false;
    try {
      if (isNew) await _saveNames();
      await _keyStore.write(key: id._name, value: secret.reveal());
      isSaved = true;
    } finally {
      if (isNew && !isSaved) {
        _names.remove(id._name);
        _file.content['names'] = [..._names];
        unawaited(_file.save());
      }
    }
  }

  Future<void> delete(SecretId id) => _delete([id._name]);

  Future<void> forgetServer(String id) =>
      _delete(_names.where((name) => name.startsWith('[${jsonEncode(id)},')));

  /// Deletes every secret, which the reader has to agree to. When Android lost
  /// the key that all of them are encrypted with, nothing else helps.
  Future<void> startOver() =>
      _keyStore.deleteAll(aOptions: _android.copyWith(resetOnError: true));

  Future<void> _delete(Iterable<String> names) async {
    for (final name in names.toList()) {
      await _keyStore.delete(key: name);
      _names.remove(name);
    }
    await _saveNames();
  }

  static Iterable<String>? _savedNames(JsonFile file) =>
      switch (file.content['names']) {
        final List<Object?> names => names.whereType<String>(),
        _ => null,
      };

  Future<void> _saveNames() async {
    _file.content['names'] = [..._names];
    await _file.save();
    if (_file.failure.value case final failure?) throw failure;
  }
}
