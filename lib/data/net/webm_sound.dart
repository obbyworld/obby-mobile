import 'dart:convert';
import 'dart:typed_data';

import 'package:obby_mobile/data/net/opus_sound.dart';

const _track = 0xae;
const _trackNumber = 0xd7;
const _trackCodec = 0x86;
const _trackHead = 0x63a2;
const _encodings = 0x6d80;
const _simpleBlock = 0xa3;
const _block = 0xa1;

/// The elements whose content we read, which are a segment, its tracks, its
/// clusters and the groups in those.
const Set<int> _containers = {0x18538067, 0x1654ae6b, _track, 0x1f43b675, 0xa0};

/// About three hours of the packets that browsers record.
const _mostPackets = 500000;

/// The sound in [webm] when it holds nothing else, as browsers record it. Null
/// for anything we do not understand.
///
/// We read the elements in one row and never look at how deep they lie, so no
/// file makes us go deeper or come back to the same byte.
OpusSound? opusIn(Uint8List webm) {
  int? track;
  String? codec;
  OpusHead? head;
  final packets = <Uint8List>[];
  var tracks = 0;
  var at = 0;
  while (at < webm.length) {
    final id = _numberAt(webm, at);
    final size = id == null ? null : _numberAt(webm, id.end);
    if (size == null) break;
    at = size.end;
    if (id!.raw == _track && ++tracks > 1) return null;
    if (_containers.contains(id.raw)) continue;
    if (size.isUnknown) return null;
    final end = at + size.value;
    // A recording that was cut off still plays up to there.
    if (end > webm.length) break;
    final content = Uint8List.sublistView(webm, at, end);
    at = end;
    switch (id.raw) {
      case _encodings:
        return null;
      case _trackNumber:
        track = content.fold<int>(0, (sum, byte) => (sum << 8) | byte);
      case _trackCodec:
        codec = latin1.decode(content);
      case _trackHead:
        head = OpusHead.parse(content);
      case _simpleBlock || _block:
        if (codec != 'A_OPUS' || head == null) return null;
        final packet = _packetIn(content, track);
        if (packet == null || packets.length == _mostPackets) return null;
        packets.add(packet);
    }
  }
  return head == null ? null : OpusSound.of(head, packets);
}

/// The one packet of a block, which starts with the track, a time of two bytes
/// and the flags.
Uint8List? _packetIn(Uint8List block, int? track) {
  final number = _numberAt(block, 0);
  if (number == null || number.value != track) return null;
  final start = number.end + 3;
  if (start >= block.length) return null;
  final hasSeveral = block[start - 1] & 0x06 != 0;
  return hasSeveral ? null : Uint8List.sublistView(block, start);
}

typedef _Number = ({int raw, int value, bool isUnknown, int end});

/// The number at [at]. The zeros in front of its first bit tell how many bytes
/// follow.
_Number? _numberAt(Uint8List bytes, int at) {
  if (at >= bytes.length || bytes[at] == 0) return null;
  final length = 9 - bytes[at].bitLength;
  if (at + length > bytes.length) return null;
  var raw = 0;
  for (var i = at; i < at + length; i++) {
    raw = (raw << 8) | bytes[i];
  }
  final most = (1 << (7 * length)) - 1;
  final value = raw & most;
  return (raw: raw, value: value, isUnknown: value == most, end: at + length);
}
