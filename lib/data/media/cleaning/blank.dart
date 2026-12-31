import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

final Uint8List _zeros = Uint8List(64 << 10);

/// Overwrites [file] from [from] up to [to] with zeros.
void blank(RandomAccessFile file, int from, int to) {
  file.setPositionSync(from);
  for (var left = to - from; left > 0; left -= _zeros.length) {
    file.writeFromSync(_zeros, 0, min(left, _zeros.length));
  }
}
