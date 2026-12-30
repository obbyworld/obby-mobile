import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// What we know about the encryption keys of a server.
enum KeysStatus {
  loading,
  ready,

  /// The key store does not answer, as before the phone is first unlocked. We
  /// try again when the app wakes up.
  unavailable,

  /// We saved them and they are gone, or older than what others know of us.
  /// Private messages stay refused until the reader agrees to a new identity,
  /// with [CommandResetEncryptionIdentity].
  lost,

  /// They are there and make no sense. The same command helps.
  damaged,

  /// A newer version of the app saved them, so an update helps.
  tooNew,

  /// The engine has them and the key store refused the last change, which a
  /// restart would undo.
  notSaved;

  /// Whether we know which chats are encrypted.
  bool get areKnown => this == ready || this == notSaved;
}

/// The encryption keys of one server. They belong to the server and not to the
/// account, since the same person goes on with the same people.
final class EncryptionKeys {
  new(this._server, this._values, this._secrets);

  final String _server;
  final ValueStore _values;
  final SecretStore _secrets;

  final ValueNotifier<KeysStatus> status = ValueNotifier(.loading);

  Secret? _newest;
  Future<void> _storing = Future.value();

  SecretId get _id => SecretId(_server, .encryptionKeys);

  /// Set while the key store may have older keys than the engine.
  ValueNotifier<bool> get _isChanging =>
      _values.of(Setting.areKeysChanging, server: _server);

  static final String _none = jsonEncode(
    const SavedKeys(version: 1, peers: []).toJson(),
  );

  /// What an engine starts from, or null when we cannot read it. That must
  /// never be mixed up with a server that has no keys yet.
  Future<String?> load() async {
    try {
      if (_newest == null && _isChanging.value) {
        throw const SecretException(.lost);
      }
      _newest ??= await _secrets.read(_id);
      if (!status.value.areKnown) status.value = .loading;
      return _newest?.reveal() ?? _none;
    } on SecretException catch (error) {
      status.value = switch (error.problem) {
        .lost => .lost,
        .unavailable => .unavailable,
      };
      return null;
    }
  }

  /// The engine took what we loaded.
  void onLoaded() {
    if (status.value == .loading) status.value = .ready;
  }

  void onRejected(KeysProblem reason) {
    if (status.value != .loading) return;
    status.value = reason == .unsupportedVersion ? .tooNew : .damaged;
  }

  void change(SavedKeys keys) {
    _newest = Secret(jsonEncode(keys.toJson()));
    _store();
  }

  /// Tries again what the key store refused.
  void retry() {
    if (status.value == .notSaved) _store();
  }

  /// Ends when the last change is stored or refused.
  Future<void> close() async {
    await _storing;
    status.dispose();
  }

  void _store() {
    final keys = _newest!;
    _storing = _storing.then((_) async {
      if (!identical(keys, _newest)) return;
      // The mark has to be on the disk before the keys can be out of date.
      _isChanging.value = true;
      await _values.file.save();
      try {
        await _secrets.save(_id, keys, replaceLost: true);
      } on SecretException {
        status.value = .notSaved;
        return;
      }
      if (!identical(keys, _newest)) return;
      _isChanging.value = false;
      status.value = .ready;
    });
  }
}
