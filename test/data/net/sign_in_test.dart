import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/data/net/sign_in.dart';

import '../../../tool/leak_chat/canary.dart';

const _issuer = 'https://id.example.test/realms/tea';

void main() {
  late Canary canary;
  late Map<String, Object?> description;
  late Map<String, String> loginAsked;
  late Map<String, String> tokenAsked;
  late Map<String, String> Function(Map<String, String> asked) signedIn;
  late Object? Function() tokens;

  setUpAll(() async => canary = await Canary.start());
  tearDownAll(() => canary.stop());

  String identityFor(String? nonce) =>
      'head.${base64Url.encode(utf8.encode(jsonEncode({'nonce': nonce})))}.sig';

  setUp(() {
    canary.forget();
    installNetworkGuard();
    addTearDown(() => HttpOverrides.global = null);
    loginAsked = tokenAsked = const {};
    description = {
      'issuer': _issuer,
      'authorization_endpoint': 'https://id.example.test/login?tenant=1',
      'token_endpoint': 'https://api.example.test/token',
    };
    signedIn = (asked) => {'code': 'c0de', 'state': asked['state']!};
    tokens = () => {
      'access_token': 'access',
      'id_token': identityFor(loginAsked['nonce']),
    };
    canary.answer = (request) async {
      final body = await utf8.decodeStream(request);
      final answer = switch (request.uri.path) {
        '/realms/tea/.well-known/openid-configuration' => description,
        '/token' => () {
          tokenAsked = Uri.splitQueryString(body);
          return tokens();
        }(),
        _ => null,
      };
      if (answer == null) {
        request.response.statusCode = HttpStatus.badRequest;
      } else {
        request.response.write(jsonEncode(answer));
      }
    };
  });

  Future<String> signIn({
    String issuer = _issuer,
    bool isOpaque = false,
    AskInBrowser? askInBrowser,
  }) async => (await signInAt(
    (
      issuer: issuer,
      clientId: 'obby',
      scopes: 'openid profile',
      isOpaque: isOpaque,
    ),
    network: canary.network,
    askInBrowser:
        askInBrowser ??
        (address) async {
          loginAsked = address.queryParameters;
          return '$signInCallback?'
              '${Uri(queryParameters: signedIn(loginAsked)).query}';
        },
  )).reveal();

  Future<SignInFailure?> failure({
    String issuer = _issuer,
    AskInBrowser? askInBrowser,
  }) async {
    try {
      await signIn(issuer: issuer, askInBrowser: askInBrowser);
      return null;
    } on SignInException catch (error) {
      return error.failure;
    }
  }

  test(
    'a sign-in proves that who asks for the token also opened the browser',
    () async {
      expect(await signIn(), identityFor(loginAsked['nonce']));
      expect(loginAsked, containsPair('tenant', '1'));
      expect(loginAsked, containsPair('scope', 'openid profile'));
      expect(loginAsked, containsPair('redirect_uri', signInCallback));
      expect(loginAsked, containsPair('code_challenge_method', 'S256'));
      expect(tokenAsked['code'], 'c0de');
      final verifier = tokenAsked['code_verifier']!;
      expect(verifier.length, 43);
      expect(
        base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes),
        '${loginAsked['code_challenge']}=',
      );
    },
  );

  test('each try has secrets of its own', () async {
    await signIn();
    final before = {...loginAsked};
    await signIn();
    for (final secret in ['state', 'nonce', 'code_challenge']) {
      expect(loginAsked[secret], isNot(before[secret]));
    }
  });

  test('a token that only the provider can read is the one for access', () {
    expect(signIn(isOpaque: true), completion('access'));
  });

  test('a provider without identity tokens gives the one for access', () {
    tokens = () => {'access_token': 'access'};
    expect(signIn(), completion('access'));
  });

  test('a slash at the end of the issuer makes no difference', () async {
    description['issuer'] = '$_issuer/';
    expect(await failure(), isNull);
    description['issuer'] = _issuer;
    expect(await failure(issuer: '$_issuer/'), isNull);
  });

  group('an answer that is not for us is refused:', () {
    for (final (name, answer) in [
      ('another state', {'code': 'c0de', 'state': 'other'}),
      ('no state', {'code': 'c0de'}),
      ('an error', {'error': 'access_denied'}),
    ]) {
      test(name, () async {
        signedIn = (_) => answer;
        expect(await failure(), SignInFailure.refused);
        expect(tokenAsked, isEmpty);
      });
    }

    test('another issuer', () async {
      signedIn = (asked) => {
        'code': 'c0de',
        'state': asked['state']!,
        'iss': 'https://evil.example.test',
      };
      expect(await failure(), SignInFailure.refused);
      expect(tokenAsked, isEmpty);
    });

    test('an identity from another sign-in', () async {
      tokens = () => {'access_token': 'a', 'id_token': identityFor('other')};
      expect(await failure(), SignInFailure.refused);
    });

    test('no token', () async {
      tokens = () => null;
      expect(await failure(), SignInFailure.refused);
    });
  });

  group('no browser opens for', () {
    Future<void> expectClosed(
      SignInFailure expected, {
      String issuer = _issuer,
    }) async {
      expect(
        await failure(issuer: issuer, askInBrowser: (_) => fail('it opened')),
        expected,
      );
    }

    test('a description of another issuer', () {
      description['issuer'] = 'https://evil.example.test';
      return expectClosed(.noProvider);
    });

    for (final endpoint in ['authorization_endpoint', 'token_endpoint']) {
      for (final address in [
        'http://id.example.test/x',
        'https://me@id.example.test/x',
        'javascript:alert(1)',
      ]) {
        test('$endpoint at $address', () {
          description[endpoint] = address;
          return expectClosed(.noProvider);
        });
      }
    }

    test('an issuer without encryption', () async {
      await expectClosed(.noProvider, issuer: 'http://id.example.test');
      expect(canary.heardNothing, isTrue);
    });

    test('a host in a private network', () {
      final before = canary.resolve;
      addTearDown(() => canary.resolve = before);
      canary.resolve = (_) => [InternetAddress('192.168.1.1')];
      return expectClosed(.unreachable);
    });

    test('a page without a description', () {
      return expectClosed(.noProvider, issuer: 'https://www.example.test');
    });
  });
}
