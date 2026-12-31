import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

final Uint8List _zeros = Uint8List(64 << 10);

/// A film that we overwrite in its place. In a trial we only find out whether
/// we understand all of it, so that one we do not stays whole.
class Film {
  new(this._file, {this.isTrial = false});

  final RandomAccessFile _file;
  final bool isTrial;

  late final int length = _file.lengthSync();

  /// Can be shorter than [count] at the end of the film.
  Uint8List read(int at, int count) {
    _file.setPositionSync(at);
    return _file.readSync(count);
  }

  void write(int at, Uint8List bytes) {
    if (isTrial) return;
    _file
      ..setPositionSync(at)
      ..writeFromSync(bytes);
  }

  /// Overwrites it with zeros from [from] up to [to].
  void blank(int from, int to) {
    if (isTrial) return;
    _file.setPositionSync(from);
    for (var left = to - from; left > 0; left -= _zeros.length) {
      _file.writeFromSync(_zeros, 0, min(left, _zeros.length));
    }
  }
}
