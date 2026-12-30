import 'dart:io';
import 'dart:typed_data';

const _reservedV4 = [
  (0x00000000, 8),
  (0x0a000000, 8),
  (0x64400000, 10),
  (0x7f000000, 8),
  (0xa9fe0000, 16),
  (0xac100000, 12),
  (0xc0000000, 24),
  (0xc0000200, 24),
  (0xc0586300, 24),
  (0xc0a80000, 16),
  (0xc6120000, 15),
  (0xc6336400, 24),
  (0xcb007100, 24),
  (0xe0000000, 3),
];

/// Whether [address] belongs to a host on the public internet. An IPv6 form
/// that carries an IPv4 address is judged by the address inside.
bool isPublicAddress(InternetAddress address) {
  final bytes = ByteData.sublistView(address.rawAddress);
  if (address.type == InternetAddressType.IPv4) {
    return _isPublicV4(bytes.getUint32(0));
  }
  if (address.type != InternetAddressType.IPv6) return false;
  final words = [for (var i = 0; i < 16; i += 2) bytes.getUint16(i)];
  final isMapped = words.take(5).every((w) => w == 0) && words[5] == 0xffff;
  final isNat64 =
      words[0] == 0x64 &&
      words[1] == 0xff9b &&
      words.getRange(2, 6).every((w) => w == 0);
  if (isMapped || isNat64) return _isPublicV4(bytes.getUint32(12));
  if (words[0] == 0x2002) return _isPublicV4(bytes.getUint32(2));
  final isGlobal = words[0] & 0xe000 == 0x2000;
  final isSpecial = words[0] == 0x2001 && words[1] < 0x200;
  final isDocumentation =
      (words[0] == 0x2001 && words[1] == 0xdb8) || words[0] == 0x3fff;
  return isGlobal && !isSpecial && !isDocumentation;
}

bool _isPublicV4(int address) => !_reservedV4.any((range) {
  final (network, length) = range;
  return address >> (32 - length) == network >> (32 - length);
});
