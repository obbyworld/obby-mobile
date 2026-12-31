import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/typed_address.dart';

void main() {
  for (final (typed, expected) in [
    ('irc.example.org', ('irc.example.org', null, null, '')),
    (' IRC.Example.org ', ('irc.example.org', null, null, '')),
    ('ircs://münchen.example', ('xn--mnchen-3ya.example', 6697, true, '')),
    ('localhost', ('localhost', null, null, '')),
    ('irc.example.org:7000', ('irc.example.org', 7000, null, '')),
    ('ircs://irc.example.org', ('irc.example.org', 6697, true, '')),
    ('irc://irc.example.org', ('irc.example.org', 6667, false, '')),
    ('wss://example.org', ('example.org', 443, true, '/')),
    ('wss://example.org:8097/irc', ('example.org', 8097, true, '/irc')),
    ('ws://example.org/irc', ('example.org', 80, false, '/irc')),
  ]) {
    test('"$typed" is a server', () {
      final (host, port, isSecure, path) = expected;
      expect(typedAddress(typed), (
        host: host,
        port: port,
        isSecure: isSecure,
        webSocketPath: path,
      ));
    });
  }

  for (final typed in [
    '',
    'two words',
    'irc.example.org:0',
    'irc.example.org:99999',
    'irc.example.org:port',
    'irc.example.org/path',
    'https://example.org',
    'ircs://ada:secret@irc.example.org',
    'ada@irc.example.org',
    'ircs://',
    'wss://irc.example.org/irc?token=secret',
  ]) {
    test('"$typed" is no server', () => expect(typedAddress(typed), isNull));
  }
}
