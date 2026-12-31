import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/in_order.dart';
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
  notSaved,

  /// The disk is full or refuses for another reason, so nothing was encrypted
  /// and no identity was made. The same command tries again.
  changeRefused,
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
  bool _isNewestStored = false;
  Future<void> _storing = Future.value();
  KeysStatus? _beforeRefusal;

  SecretId get _id => SecretId(_server, .encryptionKeys);

  /// On the disk while the key store may have older keys than the engine: the
  /// hash of what we are storing, or [_changing] before we know that. Empty
  /// when all is well.
  ValueNotifier<String> get _mark =>
      _values.of(Setting.keysMark, server: _server);

  static const _changing = 'changing';

  static String _hashOf(Secret keys) =>
      '${sha256.convert(utf8.encode(keys.reveal()))}';

  static final String _none = jsonEncode(
    const SavedKeys(version: 1, peers: []).toJson(),
  );

  /// What an engine starts from, or null when we cannot read it. That must
  /// never be mixed up with a server that has no keys yet.
  Future<String?> load() async {
    await _storing;
    _dropRefusal();
    try {
      if (_newest == null) {
        final stored = await _secrets.read(_id);
        if (_mark.value.isNotEmpty) {
          if (stored == null || _hashOf(stored) != _mark.value) {
            throw const SecretException(.lost);
          }
          _mark.value = '';
        }
        _newest = stored;
        _isNewestStored = true;
      }
      if (status.value != .ready && status.value != .notSaved) {
        status.value = .loading;
      }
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

  /// Notes that the next command may change the keys, or returns false when the
  /// disk refuses. After a stop of the app in between, the chat would go on in
  /// plain text, so the engine must not get the command then.
  Future<bool> expectChange() {
    final noted = _storing.then((_) async {
      _dropRefusal();
      final before = _mark.value;
      if (await _isMarked(_changing)) return true;
      _mark.value = before;
      _beforeRefusal = status.value;
      status.value = .changeRefused;
      return false;
    });
    // The caller hears of an error.
    _storing = noted.then((_) {}, onError: (_) {});
    return noted;
  }

  void change(SavedKeys keys) {
    _newest = Secret(jsonEncode(keys.toJson()));
    _isNewestStored = false;
    _store();
  }

  /// The engine is done with the command, and has reported any change.
  void onCommandDone() => _storing = inOrder(_storing, () {
    if (_isNewestStored) _mark.value = '';
  });

  /// Tries again what the key store refused.
  void retry() {
    _dropRefusal();
    if (status.value == .notSaved) _store();
  }

  /// Ends when the last change is stored or refused.
  Future<void> close() async {
    await _storing;
    status.dispose();
  }

  void _dropRefusal() {
    if (_beforeRefusal case final before?) {
      _beforeRefusal = null;
      if (status.value == .changeRefused) status.value = before;
    }
  }

  Future<bool> _isMarked(String mark) async {
    _mark.value = mark;
    await _values.file.save();
    return _values.file.failure.value == null;
  }

  void _store() {
    final keys = _newest!;
    _storing = inOrder(_storing, () async {
      if (!identical(keys, _newest)) return;
      await _isMarked(_hashOf(keys));
      try {
        await _secrets.save(_id, keys, replaceLost: true);
      } on SecretException {
        status.value = .notSaved;
        return;
      }
      if (!identical(keys, _newest)) return;
      _isNewestStored = true;
      _mark.value = '';
      status.value = .ready;
    });
  }
}
