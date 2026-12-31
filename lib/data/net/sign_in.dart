import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/secrets/secret.dart';

/// Who says who the reader is. With `isOpaque` only the provider can read the
/// token.
typedef SignInProvider = ({
  String issuer,
  String clientId,
  String scopes,
  bool isOpaque,
});

enum SignInFailure { unreachable, noProvider, refused, cancelled }

final class SignInException implements Exception {
  const new(this.failure);

  final SignInFailure failure;

  @override
  String toString() => 'SignInException(${failure.name})';
}

const _scheme = 'world.obby.mobile';

/// Where the provider sends the reader back to. Another app can claim it too,
/// so the code in it is of no use without the secret we keep.
const signInCallback = '$_scheme:/signed-in';

const _connectTimeout = Duration(seconds: 5);
const _answerTimeout = Duration(seconds: 15);
const _readerTimeout = Duration(minutes: 10);
const int _mostBytes = 256 * 1024;

typedef AskInBrowser = Future<String> Function(Uri address);

/// Lets the reader sign in at [provider] in the browser of the system, and
/// gives back the token for the IRC server.
Future<Secret> signInAt(
  SignInProvider provider, {
  required GateNetwork network,
  AskInBrowser askInBrowser = _askInBrowser,
}) async {
  final client = network.newClient(
    allowsPrivate: false,
    connectTimeout: _connectTimeout,
  );
  try {
    return await _SignIn(provider, client, askInBrowser).run();
  } on GateException {
    throw const SignInException(.unreachable);
  } on IOException {
    throw const SignInException(.unreachable);
  } on TimeoutException {
    throw const SignInException(.unreachable);
  } on FormatException {
    throw const SignInException(.noProvider);
  } finally {
    client.close(force: true);
  }
}

Future<String> _askInBrowser(Uri address) async {
  try {
    return await FlutterWebAuth2.authenticate(
      url: '$address',
      callbackUrlScheme: _scheme,
    );
  } on PlatformException {
    throw const SignInException(.cancelled);
  }
}

final class _SignIn {
  new(this._provider, this._client, this._askInBrowser);

  final SignInProvider _provider;
  final HttpClient _client;
  final AskInBrowser _askInBrowser;

  final String _verifier = _randomText();
  final String _state = _randomText();
  final String _nonce = _randomText();

  static final _random = Random.secure();

  static String _randomText() =>
      _encoded([for (var i = 0; i < 32; i++) _random.nextInt(256)]);

  static String _encoded(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  Future<Secret> run() async {
    final typed = _withoutSlash(_provider.issuer.trim());
    final description = await _ask(
      _safeAddress('$typed/.well-known/openid-configuration'),
    );
    if (description
        case {
          'issuer': final String issuer,
          'authorization_endpoint': final String login,
          'token_endpoint': final String tokens,
        }
        when _withoutSlash(issuer) == typed) {
      final tokenAddress = _safeAddress(tokens);
      final code = await _askReader(_safeAddress(login), issuer);
      return _tokenIn(await _ask(tokenAddress, code: code));
    }
    throw const FormatException();
  }

  static String _withoutSlash(String address) => address.endsWith('/')
      ? address.substring(0, address.length - 1)
      : address;

  static Uri _safeAddress(String address) => switch (ChatLink.parse(address)) {
    final WebLink link when !link.isPlaintext && !link.hasLogin =>
      link.contactUri,
    _ => throw const FormatException(),
  };

  Future<String> _askReader(Uri login, String issuer) async {
    final address = login.replace(
      queryParameters: {
        ...login.queryParameters,
        'response_type': 'code',
        'client_id': _provider.clientId.trim(),
        'redirect_uri': signInCallback,
        'scope': _provider.scopes.trim(),
        'state': _state,
        'nonce': _nonce,
        'code_challenge': _encoded(
          sha256.convert(ascii.encode(_verifier)).bytes,
        ),
        'code_challenge_method': 'S256',
      },
    );
    final answer = await _askInBrowser(address).timeout(
      _readerTimeout,
      onTimeout: () => throw const SignInException(.cancelled),
    );
    final fields = Uri.parse(answer).queryParameters;
    final code = fields['code'];
    if (code == null ||
        fields['state'] != _state ||
        (fields['iss'] ?? issuer) != issuer) {
      throw const SignInException(.refused);
    }
    return code;
  }

  Secret _tokenIn(Map<String, Object?> answer) {
    final access = answer['access_token'];
    final identity = answer['id_token'];
    if (!_provider.isOpaque && identity is String) {
      if (_nonceIn(identity) != _nonce) {
        throw const SignInException(.refused);
      }
      return Secret(identity);
    }
    return access is String
        ? Secret(access)
        : throw const SignInException(.refused);
  }

  static Object? _nonceIn(String identity) => switch (identity.split('.')) {
    [_, final claims, _] => switch (jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(claims))),
    )) {
      {'nonce': final nonce} => nonce,
      _ => null,
    },
    _ => null,
  };

  /// Asks for a description, or with the [code] for a token.
  Future<Map<String, Object?>> _ask(Uri address, {String? code}) async {
    final request = await (code == null
        ? _client.getUrl(address)
        : _client.postUrl(address));
    request
      ..followRedirects = false
      ..headers.set(HttpHeaders.acceptHeader, 'application/json')
      ..headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (code != null) {
      final fields = Uri(
        queryParameters: {
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': signInCallback,
          'client_id': _provider.clientId.trim(),
          'code_verifier': _verifier,
        },
      ).query;
      request
        ..headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
        )
        ..contentLength = fields.length
        ..write(fields);
    }
    final response = await request.close().timeout(_answerTimeout);
    if (response.statusCode != HttpStatus.ok) {
      throw SignInException(code == null ? .noProvider : .refused);
    }
    final bytes = BytesBuilder();
    await for (final part in response.timeout(_answerTimeout)) {
      bytes.add(part);
      if (bytes.length > _mostBytes) throw const FormatException();
    }
    return switch (jsonDecode(utf8.decode(bytes.takeBytes()))) {
      final Map<String, Object?> answer => answer,
      _ => throw const FormatException(),
    };
  }
}
