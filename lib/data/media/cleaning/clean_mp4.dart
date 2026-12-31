import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:obby_mobile/data/media/cleaning/blank.dart';

/// The index of a film. One of three hours has about 10 MB.
const int _largestIndex = 64 << 20;
const _mostBoxes = 10000;

final int _moov = _type('moov');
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
  'stsh sdtp sbgp sgpd subs saiz saio',
);

/// The boxes that begin with the time they were made.
final Set<int> _dated = _types('mvhd tkhd mdhd');

final Set<int> _containers = _types('mdia minf stbl edts dinf');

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
bool cleanMp4(RandomAccessFile film) {
  final length = film.lengthSync();
  final hidden = <_Range>[];
  var hasIndex = false;
  var hasFragments = false;
  var at = 0;
  for (var count = 0; at < length; count++) {
    if (count == _mostBoxes || length - at < 8) return false;
    film.setPositionSync(at);
    final head = film.readSync(16);
    final box = _boxAt(ByteData.sublistView(head), 0, length - at);
    if (box == null) return false;
    final (:type, :start, :end) = box;
    if (!_outerParts.contains(type)) {
      film
        ..setPositionSync(at + 4)
        ..writeFromSync(_name(_free));
      blank(film, at + start, at + end);
    } else if (type == _type('moof')) {
      hasFragments = true;
    } else if (type == _moov) {
      if (hasIndex || end - start > _largestIndex) return false;
      hasIndex = true;
      film.setPositionSync(at + start);
      final index = film.readSync(end - start);
      if (index.length < end - start) return false;
      final found = _cleanIndex(index);
      if (found == null) return false;
      hidden.addAll(found);
      film
        ..setPositionSync(at + start)
        ..writeFromSync(index);
    }
    at += end;
  }
  // The parts of a film that comes in pieces are not listed in its index.
  if (!hasIndex || hidden.isNotEmpty && hasFragments) return false;
  // Tables that name the same bytes again and again would never end.
  if (hidden.fold(0, (sum, it) => sum + it.to - it.from) > length) return false;
  for (final (:from, :to) in hidden) {
    if (to > length) return false;
    blank(film, from, to);
  }
  return true;
}

typedef _Range = ({int from, int to});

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

/// Cleans the content of the box `moov`, and returns where the tracks lie that
/// nobody sees or hears.
List<_Range>? _cleanIndex(Uint8List index) {
  final data = ByteData.sublistView(index);
  final hidden = <_Range>[];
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
          track.hideRecorder();
          open.add((from: start, to: end));
        } else {
          final samples = track.samples();
          if (samples == null) return null;
          hidden.addAll(samples);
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
  return hidden;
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

  /// Null when its tables make no sense.
  List<_Range>? samples() {
    final sizes = _table('stsz', header: 12);
    final small = _table('stco', header: 8);
    final chunks = small ?? _table('co64', header: 8);
    final runs = _table('stsc', header: 8);
    if (sizes == null || chunks == null || runs == null) return null;
    final width = small == null ? 8 : 4;
    final sameSize = _data.getUint32(sizes.from + 4);
    final samples = _data.getUint32(sizes.from + 8);
    final count = _data.getUint32(chunks.from + 4);
    final runCount = _data.getUint32(runs.from + 4);
    if (sameSize == 0 && sizes.to - sizes.from - 12 < samples * 4 ||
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
      if (sameSize > 0) {
        length = (last - sample) * sameSize;
        sample = last;
      }
      for (; sample < last; sample++) {
        length += _data.getUint32(sizes.from + 12 + sample * 4);
      }
      final place = chunks.from + 8 + chunk * width;
      final from = small == null
          ? _data.getUint64(place)
          : _data.getUint32(place);
      if (from < 0 || length < 0) return null;
      found.add((from: from, to: from + length));
    }
    return sample < samples ? null : found;
  }

  _Range? _table(String name, {required int header}) {
    final box = _boxes[_type(name)];
    return box == null || box.to - box.from < header ? null : box;
  }
}
