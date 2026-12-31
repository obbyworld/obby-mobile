import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/settings/ignore_list.dart';

void main() {
  bool hides(String pattern, String nick, {String? host}) =>
      IgnoreList([pattern], fold: ObbyClient.fold).hides(nick, host: host);

  test('a pattern has to match the whole name', () {
    expect(hides('eve!*@*', 'Eve', host: 'home.example'), isTrue);
    expect(hides('eve!*@*', 'Eve'), isTrue);
    expect(hides('eve!*@*', 'evelyn'), isFalse);
    expect(hides('eve!*@*', 'steve'), isFalse);
    expect(hides('troll*!*@*', 'troll42'), isTrue);
    expect(hides('ev?!*@*', 'eva'), isTrue);
    expect(hides('ev?!*@*', 'ev'), isFalse);
    expect(hides('*!*@spam.example', 'bob', host: 'spam.example'), isTrue);
    expect(hides('*!*@spam.example', 'bob', host: 'spamXexample'), isFalse);
    expect(hides('*!*@spam.example', 'bob'), isFalse);
  });

  test('brackets and braces are the same letters', () {
    expect(hides('bob[away]!*@*', 'BOB{away}'), isTrue);
    expect(hides(r'a\*!*@*', 'a|b'), isTrue);
  });

  test('only what can match somebody gets on the list', () {
    expect(ignorePatternOf(' eve '), 'eve!*@*');
    expect(ignorePatternOf('*!*@spam.example'), '*!*@spam.example');
    for (final typed in ['', 'a b', 'eve!', 'eve@host', 'eve!user@host']) {
      expect(ignorePatternOf(typed), isNull, reason: typed);
    }
  });
}
