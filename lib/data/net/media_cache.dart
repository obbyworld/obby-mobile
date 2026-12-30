import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:obby_mobile/data/net/media_format.dart';

/// Media that is on this device. It has no address.
final class GatedFile {
  const new(this.file, this.format);

  final File file;
  final MediaFormat format;

  Future<Uint8List> readBytes() => file.readAsBytes();
}

/// Fetched files on disk, one folder per server. The files used longest ago go
/// first when the limit is reached.
final class MediaCache {
  new(this.directory, {required this.mostBytes});

  final Directory directory;
  final int mostBytes;

  // Insertion order is the order of use, oldest first.
  final _sizes = <String, int>{};
  late final Future<void> _ready = _readFolder();
  var _nextPart = 0;

  Future<GatedFile?> find(String server, String address) async {
    await _ready;
    final name = _nameOf(server, address);
    for (final format in MediaFormat.values) {
      final path = '$name.${format.name}';
      final size = _sizes.remove(path);
      if (size == null) continue;
      final file = File('${directory.path}/$path');
      // The system clears cache folders on its own when space runs out.
      if (!file.existsSync()) return null;
      _sizes[path] = size;
      await file.setLastModified(DateTime.now());
      return GatedFile(file, format);
    }
    return null;
  }

  /// A new file for a download that is not complete yet.
  Future<File> newPart() async {
    await _ready;
    return await File('${directory.path}/${_nextPart++}.part')
        .create(recursive: true);
  }

  Future<GatedFile> keep(
    File part,
    String server,
    String address,
    MediaFormat format,
  ) async {
    final path = '${_nameOf(server, address)}.${format.name}';
    final file = File('${directory.path}/$path');
    await file.parent.create(recursive: true);
    _sizes.remove(path);
    _sizes[path] = await part.length();
    await part.rename(file.path);
    await _makeRoom(keeping: path);
    return GatedFile(file, format);
  }

  /// Deletes what [server] made us load.
  Future<void> forget(String server) async {
    await _ready;
    final folder = _hash(server);
    _sizes.removeWhere((path, _) => path.startsWith('$folder/'));
    final files = Directory('${directory.path}/$folder');
    if (files.existsSync()) await files.delete(recursive: true);
  }

  Future<void> _makeRoom({required String keeping}) async {
    var total = _sizes.values.fold(0, (sum, size) => sum + size);
    final oldest = Queue.of(_sizes.keys);
    while (total > mostBytes && oldest.isNotEmpty) {
      final path = oldest.removeFirst();
      if (path == keeping) continue;
      total -= _sizes.remove(path) ?? 0;
      final file = File('${directory.path}/$path');
      if (file.existsSync()) await file.delete();
    }
  }

  Future<void> _readFolder() async {
    if (!directory.existsSync()) return;
    final found = <({String path, FileStat stat})>[];
    await for (final entry in directory.list(recursive: true)) {
      if (entry is! File) continue;
      if (entry.path.endsWith('.part')) {
        await entry.delete();
        continue;
      }
      final segments = entry.uri.pathSegments;
      final path = segments.skip(segments.length - 2).join('/');
      found.add((path: path, stat: entry.statSync()));
    }
    found.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
    for (final (:path, :stat) in found) {
      _sizes[path] = stat.size;
    }
  }

  String _nameOf(String server, String address) =>
      '${_hash(server)}/${_hash(address)}';

  String _hash(String text) => '${sha256.convert(utf8.encode(text))}';
}
