import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:obby_mobile/data/media/cleaning/film.dart';

/// The index of a film. One of three hours has about 10 MB.
const int _largestIndex = 64 << 20;
const _mostBoxes = 10000;

/// The places in a film that have its pictures and its sound. More would take
/// too much memory.
const int _mostRanges = 1 << 20;

final int _moov = _type('moov');
final int _moof = _type('moof');
final int _trak = _type('trak');
final int _free = _type('free');

/// The parts that play the film. All the others go, because cameras invent
/// their own for where, when and with what it was taken.
final Set<int> _outerParts = _types(
  'ftyp styp moov moof mdat sidx ssix mfra pdin',
);
final Set<int> _parts = _types(
  'mvhd mvex trak tkhd tapt edts elst tref mdia mdhd elng hdlr minf vmhd smhd '
  'gmhd dinf dref stbl stsd stts ctts cslg stsc stsz stz2 stco co64 stss stps '
  'stsh sdtp sbgp sgpd subs saiz saio mfhd traf tfhd tfdt trun',
);

/// The boxes that begin with the time they were made.
final Set<int> _dated = _types('mvhd tkhd mdhd');

final Set<int> _containers = _types('mdia minf stbl edts dinf traf');

/// The pictures and the sound of a film. Cameras write where they were into
/// others, among them the ones for subtitles.
final Set<int> _shown = _types('vide soun');

Set<int> _types(String names) => {
  for (final name in names.split(' ')) _type(name),
};

int _type(String name) =>
    name.codeUnits.fold(0, (type, letter) => (type << 8) | letter);

Uint8List _name(int type) =>
    Uint8List.sublistView(ByteData(4)..setUint32(0, type));

/// Overwrites everything in the MP4, MOV or M4A [film] that is not its pictures
/// or its sound, and returns false when we do not understand it. Each part
/// keeps its size and its place, so nothing else has to change.
///
/// The film of an iPhone is a MOV, which many hosts and browsers refuse. It
/// comes out as MP4 when MP4 can hold its sound.
bool cleanMp4(Film film) {
  final Film(:length) = film;
  final media = <_Range>[];
  _Index? main;
  var isInPieces = false;
  _Range? brands;
  var at = 0;
  for (var count = 0; at < length; count++) {
    if (count == _mostBoxes || length - at < 8) return false;
    final head = film.read(at, 16);
    final box = _boxAt(ByteData.sublistView(head), 0, length - at);
    if (box == null) return false;
    final (:type, :start, :end) = box;
    if (!_outerParts.contains(type)) {
      film
        ..write(at + 4, _name(_free))
        ..blank(at + start, at + end);
    } else if (type == _type('ftyp')) {
      brands = (from: at + start, to: at + end);
    } else if (type == _type('mdat')) {
      media.add((from: at + start, to: at + end));
    } else if (type == _moov || type == _moof) {
      final isMain = type == _moov;
      if (isMain && main != null || end - start > _largestIndex) return false;
      final index = film.read(at + start, end - start);
      if (index.length < end - start) return false;
      final found = _cleanIndex(index);
      if (found == null) return false;
      isMain ? main = found : isInPieces = true;
      film.write(at + start, index);
    }
    at += end;
  }
  // The index does not say where the pieces of a film have what.
  if (main == null || main.hidesTrack && isInPieces) return false;
  if (!isInPieces) _blankAround(film, media, main.shown);
  if (brands != null && main.fitsMp4) _nameMp4(film, brands);
  return true;
}

/// Overwrites what lies in [media] and is not [shown]: the tracks that we hid,
/// and what some cameras write between the pictures without telling.
void _blankAround(Film film, List<_Range> media, List<_Range> shown) {
  shown.sortBy<num>((it) => it.from);
  var next = 0;
  for (final box in media) {
    for (var at = box.from; at < box.to;) {
      while (next < shown.length && shown[next].to <= at) {
        next++;
      }
      final (:from, :to) = next < shown.length
          ? shown[next]
          : (from: box.to, to: box.to);
      film.blank(at, min(from, box.to));
      at = from < box.to ? to : box.to;
    }
  }
}

void _nameMp4(Film film, _Range brands) {
  const longest = 1 << 10;
  if (brands.to - brands.from > longest) return;
  final names = ByteData.sublistView(
    film.read(brands.from, brands.to - brands.from),
  );
  for (var at = 0; at + 4 <= names.lengthInBytes; at += 4) {
    if (names.getUint32(at) == _type('qt  ')) {
      film.write(brands.from + at, _name(_type('mp42')));
    }
  }
}

typedef _Range = ({int from, int to});

/// Where the pictures and the sound lie, and whether there was more.
typedef _Index = ({List<_Range> shown, bool hidesTrack, bool fitsMp4});

typedef _Box = ({int type, int start, int end});

/// The box at [at], where its content starts, and where it ends.
_Box? _boxAt(ByteData data, int at, int room) {
  if (data.lengthInBytes - at < 8) return null;
  final short = data.getUint32(at);
  if (short == 1 && data.lengthInBytes - at < 16) return null;
  final start = short == 1 ? 16 : 8;
  final size = switch (short) {
    0 => room,
    1 => data.getUint64(at + 8),
    _ => short,
  };
  if (size < start || size > room) return null;
  return (type: data.getUint32(at + 4), start: at + start, end: at + size);
}

/// Cleans the content of the box `moov`, or of the `moof` of one piece.
_Index? _cleanIndex(Uint8List index) {
  final data = ByteData.sublistView(index);
  final shown = <_Range>[];
  var hidesTrack = false;
  final sounds = <bool>[];
  // Each entry is the content of a box that we still have to read.
  final open = <_Range>[(from: 0, to: index.length)];
  for (var count = 0; open.isNotEmpty;) {
    final (:from, :to) = open.removeLast();
    var at = from;
    while (at < to) {
      if (++count > _mostBoxes) return null;
      // Old films end a list of boxes with four zeros.
      if (to - at == 4 && data.getUint32(at) == 0) break;
      final box = _boxAt(data, at, to - at);
      if (box == null) return null;
      final (:type, :start, :end) = box;
      // The whole index, packed.
      if (type == _type('cmov')) return null;
      if (type == _trak) {
        final track = _Track.read(data, start, end);
        if (track == null) return null;
        if (_shown.contains(track.handler)) {
          final samples = track.samples();
          if (samples == null) return null;
          if (shown.length + samples.length > _mostRanges) return null;
          shown.addAll(samples);
          track.hideRecorder();
          if (track.handler == _type('soun')) sounds.add(track.fitMp4());
          open.add((from: start, to: end));
        } else {
          hidesTrack = true;
          data.setUint32(at + 4, _free);
          index.fillRange(start, end, 0);
        }
      } else if (!_parts.contains(type)) {
        data.setUint32(at + 4, _free);
        index.fillRange(start, end, 0);
      } else if (_containers.contains(type)) {
        open.add((from: start, to: end));
      } else if (_dated.contains(type)) {
        if (end - start < 20) return null;
        final isLong = index[start] == 1;
        index.fillRange(start + 4, start + 4 + (isLong ? 16 : 8), 0);
      } else if (type == _type('hdlr') && end - start > 12) {
        // Who made the program that wrote it, and its name.
        index.fillRange(start + 12, end, 0);
      }
      at = end;
    }
  }
  // An iPhone can add a second sound of a kind that players skip.
  return (
    shown: shown,
    hidesTrack: hidesTrack,
    fitsMp4: sounds.isEmpty || sounds.contains(true),
  );
}

/// Where a track has its samples: each of its tables is a box in `stbl`.
class _Track {
  new _(this._data, this._boxes, this.handler);

  static _Track? read(ByteData data, int start, int end) {
    final boxes = <int, _Range>{};
    final open = <_Range>[(from: start, to: end)];
    for (var count = 0; open.isNotEmpty;) {
      final (:from, :to) = open.removeLast();
      var at = from;
      while (at < to && !(to - at == 4 && data.getUint32(at) == 0)) {
        final box = ++count > _mostBoxes ? null : _boxAt(data, at, to - at);
        if (box == null) return null;
        final range = (from: box.start, to: box.end);
        if (_containers.contains(box.type)) open.add(range);
        // QuickTime has a second handler, for the data, behind the first.
        boxes.putIfAbsent(box.type, () => range);
        at = box.end;
      }
    }
    final handler = boxes[_type('hdlr')];
    if (handler == null || handler.to - handler.from < 12) return null;
    return _Track._(data, boxes, data.getUint32(handler.from + 8));
  }

  final ByteData _data;
  final Map<int, _Range> _boxes;
  final int handler;

  /// Each kind of picture and sound names the maker of its encoder, and a
  /// picture has room for the name of the camera.
  void hideRecorder() {
    final kinds = _boxes[_type('stsd')];
    if (kinds == null) return;
    var at = kinds.from + 8;
    while (at + 36 <= kinds.to) {
      final size = _data.getUint32(at);
      _data.setUint32(at + 20, 0);
      if (handler == _type('vide') && size >= 82 && at + size <= kinds.to) {
        for (var byte = at + 50; byte < at + 82; byte++) {
          _data.setUint8(byte, 0);
        }
      }
      if (size < 36) return;
      at += size;
    }
  }

  /// Describes AAC the way MP4 does. A MOV has more numbers before the details
  /// of the decoder, and packs those into a box that only its own players open.
  /// Returns false for a sound that is not described like that.
  bool fitMp4() {
    const numbers = 36;
    const moreNumbers = 16;
    final kinds = _boxes[_type('stsd')];
    if (kinds == null) return false;
    final start = kinds.from + 8;
    final entry = _boxAt(_data, start, kinds.to - start);
    if (entry == null || entry.type != _type('mp4a')) return false;
    final version = start + 16;
    if (entry.end < start + numbers + moreNumbers) return false;
    if (_data.getUint16(version) == 0) {
      return _find('esds', (from: start + numbers, to: entry.end)) != null;
    }
    if (_data.getUint16(version) != 1) return false;
    final parts = (from: start + numbers + moreNumbers, to: entry.end);
    final wave = _find('wave', parts);
    if (wave == null || wave.to - wave.from < 8) return false;
    final details = _find('esds', (from: wave.from + 8, to: wave.to));
    if (details == null) return false;
    final rest = wave.to - details.to;
    if (rest > 0 && rest < 8) return false;
    _data
      ..setUint16(version, 0)
      // How a MOV packs its sound. MP4 has zeros there.
      ..setUint32(start + 28, 0);
    _setFree(start + numbers, start + numbers + moreNumbers);
    _setFree(wave.from, details.from);
    if (rest > 0) _setFree(details.to, wave.to);
    return true;
  }

  _Range? _find(String name, _Range parts) {
    for (var at = parts.from; at < parts.to;) {
      final box = _boxAt(_data, at, parts.to - at);
      if (box == null) return null;
      if (box.type == _type(name)) return (from: at, to: box.end);
      at = box.end;
    }
    return null;
  }

  void _setFree(int from, int to) {
    for (var at = from; at < to; at++) {
      _data.setUint8(at, 0);
    }
    _data
      ..setUint32(from, to - from)
      ..setUint32(from + 4, _free);
  }

  /// How many bytes so many samples of a sound have together, as its
  /// description says. Null when it does not say so.
  ({int bytes, int samples})? get _packet {
    final kinds = _boxes[_type('stsd')];
    if (kinds == null || kinds.to < kinds.from + 36) return null;
    final start = kinds.from + 8;
    final room = kinds.to - start;
    final packet = switch (_data.getUint16(start + 16)) {
      0 => (
        bytes: _data.getUint16(start + 24) * _data.getUint16(start + 26) ~/ 8,
        samples: 1,
      ),
      1 when room >= 48 => (
        bytes: _data.getUint32(start + 44),
        samples: _data.getUint32(start + 36),
      ),
      2 when room >= 72 => (
        bytes: _data.getUint32(start + 64),
        samples: _data.getUint32(start + 68),
      ),
      _ => (bytes: 0, samples: 0),
    };
    return packet.bytes == 0 || packet.samples == 0 ? null : packet;
  }

  /// Null when its tables make no sense.
  List<_Range>? samples() {
    final sizes = _table('stsz', header: 12);
    final small = _table('stco', header: 8);
    final chunks = small ?? _table('co64', header: 8);
    final runs = _table('stsc', header: 8);
    if (sizes == null || chunks == null || runs == null) return null;
    final width = small == null ? 8 : 4;
    final namedSize = _data.getUint32(sizes.from + 4);
    // Old programs count each sample of a sound as one byte.
    final packet = namedSize == 1 && handler == _type('soun')
        ? _packet
        : (bytes: namedSize, samples: 1);
    if (packet == null) return null;
    final samples = _data.getUint32(sizes.from + 8);
    final count = _data.getUint32(chunks.from + 4);
    final runCount = _data.getUint32(runs.from + 4);
    if (namedSize == 0 && sizes.to - sizes.from - 12 < samples * 4 ||
        chunks.to - chunks.from - 8 < count * width ||
        runs.to - runs.from - 8 < runCount * 12) {
      return null;
    }
    final found = <_Range>[];
    var sample = 0;
    var run = 0;
    for (var chunk = 0; chunk < count && sample < samples; chunk++) {
      final entry = runs.from + 8 + run * 12;
      if (runCount == 0) return null;
      if (run + 1 < runCount && _data.getUint32(entry + 12) == chunk + 1) {
        run++;
      }
      final inChunk = _data.getUint32(runs.from + 8 + run * 12 + 4);
      final last = min(sample + inChunk, samples);
      var length = 0;
      if (namedSize > 0) {
        length = ((last - sample) * packet.bytes / packet.samples).ceil();
        sample = last;
      }
      for (; sample < last; sample++) {
        length += _data.getUint32(sizes.from + 12 + sample * 4);
      }
      final place = chunks.from + 8 + chunk * width;
      final from = small == null
          ? _data.getUint64(place)
          : _data.getUint32(place);
      final to = from + length;
      if (from < 0 || to < from) return null;
      if (found.lastOrNull case final last? when last.to == from) {
        found.last = (from: last.from, to: to);
      } else {
        if (found.length == _mostRanges) return null;
        found.add((from: from, to: to));
      }
    }
    return sample < samples ? null : found;
  }

  _Range? _table(String name, {required int header}) {
    final box = _boxes[_type(name)];
    return box == null || box.to - box.from < header ? null : box;
  }
}
