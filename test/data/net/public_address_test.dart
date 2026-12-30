import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/public_address.dart';

void main() {
  for (final (address, isPublic) in [
    ('1.1.1.1', true),
    ('93.184.216.34', true),
    ('172.15.0.1', true),
    ('172.32.0.1', true),
    ('100.63.255.255', true),
    ('100.128.0.1', true),
    ('223.255.255.255', true),
    ('0.0.0.0', false),
    ('0.1.2.3', false),
    ('10.0.0.1', false),
    ('100.64.0.1', false),
    ('127.0.0.1', false),
    ('127.255.255.255', false),
    ('169.254.169.254', false),
    ('172.16.0.1', false),
    ('172.31.255.255', false),
    ('192.0.0.1', false),
    ('192.0.2.1', false),
    ('192.168.0.1', false),
    ('198.18.0.1', false),
    ('198.19.255.255', false),
    ('224.0.0.1', false),
    ('240.0.0.1', false),
    ('255.255.255.255', false),
    ('2606:4700:4700::1111', true),
    ('2001:4860:4860::8888', true),
    ('::', false),
    ('::1', false),
    ('fe80::1', false),
    ('fec0::1', false),
    ('fc00::1', false),
    ('fd12:3456::1', false),
    ('ff02::1', false),
    ('2001:db8::1', false),
    ('2001::1', false),
    ('3fff::1', false),
    ('100::1', false),
    ('::ffff:1.1.1.1', true),
    ('::ffff:127.0.0.1', false),
    ('::ffff:192.168.0.1', false),
    ('::127.0.0.1', false),
    ('64:ff9b::1.1.1.1', true),
    ('64:ff9b::10.0.0.1', false),
    ('64:ff9b:1::1.1.1.1', false),
    ('2002:0101:0101::1', true),
    ('2002:7f00:0001::1', false),
    ('2002:c0a8:0001::1', false),
  ]) {
    test('$address is ${isPublic ? 'public' : 'not public'}', () {
      expect(isPublicAddress(InternetAddress(address)), isPublic);
    });
  }
}
