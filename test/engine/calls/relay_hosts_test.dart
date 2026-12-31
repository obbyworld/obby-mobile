import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/engine/calls/relay_hosts.dart';

void main() {
  Set<String> unknown(String url, {List<String> accepted = const []}) =>
      unknownRelays(
        [url],
        host: 'Irc.Example.org',
        address: InternetAddress('192.0.2.1'),
        accepted: accepted,
      );

  test('the server itself needs no question', () {
    expect(unknown('turn:irc.example.org:3478?transport=udp'), isEmpty);
    expect(unknown('turns:voice.irc.example.org'), isEmpty);
    expect(unknown('turn:192.0.2.1:3478'), isEmpty);
  });

  test('any other machine needs one', () {
    expect(unknown('turn:192.0.2.2:3478'), {'192.0.2.2'});
    expect(unknown('stun:example.org'), {'example.org'});
    expect(unknown('turn:evilirc.example.org'), {'evilirc.example.org'});
    expect(unknown('turn:[2001:db8::1]:3478'), {'2001:db8::1'});
  });

  test('what the reader accepted is not asked again', () {
    expect(unknown('turn:192.0.2.2', accepted: ['192.0.2.2']), isEmpty);
    expect(unknown('turn:192.0.2.3', accepted: ['192.0.2.2']), {'192.0.2.3'});
  });
}
