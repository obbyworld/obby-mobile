import 'dart:io';
import 'dart:typed_data';

import 'package:obby_mobile/data/media/cleaning/blank.dart';

const _segment = 0x18538067;
const _info = 0x1549a966;
const _tracks = 0x1654ae6b;
const _track = 0xae;
const _cluster = 0x1f43b675;
const _void = 0xec;
const _trackKind = 0x83;

/// The library and the program that wrote it. A film has to have both.
const _writers = {0x4d80, 0x5741};

/// What a recorder writes about itself, the time and the place, and files that
/// come along.
const Set<int> _metadata = {
  0x1254c367, // The tags.
  0x1941a469, // The attached files.
  0x1043a770, // The chapters.
  0x7ba9, // The title.
  0x4461, // The date.
  0x73a4, 0x3cb923, 0x3eb923, 0x4444, // The numbers of this file and others.
  0x7384, 0x3c83ab, 0x3e83bb, // Their names.
  0x536e, // The name of a track, which can be the one of a microphone.
  0xbf, // The sum of what we change.
  _void,
};

/// The parts inside of a cluster, which has no size in a file that was written
/// while it was recorded.
const _mostParts = 5000000;

/// Overwrites what the WebM or Matroska [film] says about its recorder, and
/// returns false when we do not understand it. Each part keeps its size and its
/// place.
bool cleanWebm(RandomAccessFile film) {
  final length = film.lengthSync();
  var hasTracks = false;
  var at = 0;
  for (var count = 0; at < length; count++) {
    if (count == _mostParts) return false;
    film.setPositionSync(at);
    final head = film.readSync(12);
    final id = _numberIn(head, 0, isId: true);
    final size = id == null ? null : _numberIn(head, id.length);
    // Nothing but the end of a recording that was cut off.
    if (size == null) return hasTracks && length - at < 12;
    final start = at + id!.length + size.length;
    final isOpen = size.value == null;
    switch (id.value) {
      case _segment || _info || _tracks || _track:
        hasTracks |= id.value == _tracks;
        at = start;
        continue;
      case _cluster when isOpen:
        at = start;
        continue;
    }
    if (isOpen) return false;
    final end = start + size.value!;
    if (_metadata.contains(id.value) || _writers.contains(id.value)) {
      if (end > length) return false;
      if (_writers.contains(id.value)) {
        blank(film, start, end);
      } else {
        _overwrite(film, at, start, end);
      }
    } else if (id.value == _trackKind) {
      film.setPositionSync(start);
      // Pictures and sound. Others can tell the place second by second.
      if (film.readByteSync() case 1 || 2) {
      } else {
        return false;
      }
    }
    at = end;
  }
  return hasTracks;
}

/// Makes the part from [at] to [end] one that every reader leaves out.
void _overwrite(RandomAccessFile film, int at, int start, int end) {
  film.setPositionSync(at);
  final length = start - at;
  // One byte for the kind, and the others for the size, with as many zeros in
  // front as that takes.
  final head = Uint8List(length.clamp(2, 9))..[0] = _void;
  blank(film, start, end);
  film.setPositionSync(at);
  var size = end - at - head.length;
  for (var i = head.length - 1; i > 0; i--) {
    head[i] = size & 0xff;
    size >>= 8;
  }
  head[1] |= 1 << (9 - head.length);
  film.writeFromSync(head);
  // The rest of a longer head is part of what is left out.
  blank(film, at + head.length, start);
}

/// A number of up to eight bytes. The zeros in front of its first bit tell how
/// many. It is null for a size that nobody knew.
({int? value, int length})? _numberIn(
  Uint8List bytes,
  int at, {
  bool isId = false,
}) {
  if (at >= bytes.length || bytes[at] == 0) return null;
  final length = 9 - bytes[at].bitLength;
  if (at + length > bytes.length || isId && length > 4) return null;
  var raw = 0;
  for (var i = at; i < at + length; i++) {
    raw = (raw << 8) | bytes[i];
  }
  if (isId) return (value: raw, length: length);
  final most = (1 << (7 * length)) - 1;
  return (value: raw & most == most ? null : raw & most, length: length);
}
