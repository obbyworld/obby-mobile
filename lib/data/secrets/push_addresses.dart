import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/in_order.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';

/// Where a server pushes to, at which host and for which account. One account
/// can have several names, and `login` is the one that the reader gave.
typedef PushAddress = ({String host, String account, String login, String url});

/// The addresses that a server has from us until it said that it forgot them.
/// Whoever knows one can send to this phone, so they are secrets.
final class PushAddresses {
  new(this._server, this._secrets);

  final String _server;
  final SecretStore _secrets;
  Set<PushAddress> _all = {};
  bool _isLoaded = false;
  bool _isClosed = false;
  Future<void> _work = Future.value();

  SecretId get _id => SecretId(_server, .pushAddresses);

  Set<PushAddress> get all => _all;

  /// Returns false while the key store does not answer.
  Future<bool> load() async {
    await (_work = inOrder(_work, () async {
      if (_isLoaded) return;
      try {
        _all = _read(await _secrets.read(_id));
        _isLoaded = true;
      } on SecretException catch (error) {
        _isLoaded = error.problem == .lost;
      }
    }));
    return _isLoaded;
  }

  static Set<PushAddress> _read(Secret? saved) => {
    if (saved != null)
      if (jsonDecode(saved.reveal()) case final List<Object?> all)
        for (final it in all)
          if (it case [
            final String host,
            final String account,
            final String login,
            final String url,
          ])
            (host: host, account: account, login: login, url: url),
  };

  /// Returns whether it is saved, which has to be before the server gets it.
  Future<bool> add(PushAddress address) =>
      _save((saved) => {...saved, address});

  /// One that we cannot save stays, and the server forgets it once more.
  Future<void> remove(PushAddress address) =>
      _save((saved) => saved.difference({address}));

  Future<bool> _save(
    Set<PushAddress> Function(Set<PushAddress> saved) change,
  ) async {
    var isSaved = false;
    await (_work = inOrder(_work, () async {
      final all = change(_all);
      isSaved = setEquals(all, _all);
      if (isSaved || _isClosed) return;
      try {
        all.isEmpty
            ? await _secrets.delete(_id)
            : await _secrets.save(
                _id,
                Secret(
                  jsonEncode([
                    for (final (:host, :account, :login, :url) in all)
                      [host, account, login, url],
                  ]),
                ),
                replaceLost: true,
              );
        _all = all;
        isSaved = true;
      } on SecretException {
        // It answers again after the first unlock of the phone.
      }
    }));
    return isSaved;
  }

  /// The secrets of the server may go now, and none comes back.
  void close() => _isClosed = true;
}
