import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:crypto/crypto.dart';
import 'package:obby_mobile/data/net/media_format.dart';

/// Media that is on this device. It has no address.
final class GatedFile {
  const new(this.file, this.format, {this.size});

  final File file;
  final MediaFormat format;

  /// Of a picture we could measure, in its own pixels.
  final Size? size;

  Future<Uint8List> readBytes() => file.readAsBytes();
}

/// What a file is kept for. A chat that has its own files may leave nothing
/// behind, and all others of a server share theirs.
typedef MediaKey = ({String server, String? chat, String address});

/// Fetched files on disk, one folder per server, and one folder in there for
/// each chat that may leave nothing behind. The files used longest ago go first
/// when the limit is reached.
final class MediaCache {
  new(this.directory, {required this.mostBytes});

  final Directory directory;
  final int mostBytes;

  // Insertion order is the order of use, oldest first.
  final _kept = <String, ({GatedFile media, int bytes})>{};

  /// Completes once nothing is left that had to go with its chat.
  late final Future<void> isReady = _readFolder();
  var _nextPart = 0;

  Future<GatedFile?> find(MediaKey key) async {
    await isReady;
    final name = _nameOf(key);
    final kept = _kept.remove(name);
    // The system clears cache folders on its own when space runs out.
    if (kept == null || !kept.media.file.existsSync()) return null;
    _kept[name] = kept;
    await kept.media.file.setLastModified(DateTime.now());
    return kept.media;
  }

  /// The size of a picture we have, without a look at the disk.
  Size? sizeOf(MediaKey key) => _kept[_nameOf(key)]?.media.size;

  /// A new file for a download that is not complete yet.
  Future<File> newPart() async {
    await isReady;
    return await File('${directory.path}/${_nextPart++}.part')
        .create(recursive: true);
  }

  Future<GatedFile> keep(
    File part,
    MediaKey key,
    MediaFormat format, {
    Size? size,
  }) async {
    final name = _nameOf(key);
    final measured = size == null
        ? ''
        : '.${size.width.round()}x${size.height.round()}';
    final file = File('${directory.path}/$name$measured.${format.name}');
    await _delete(name);
    final bytes = await part.length();
    // In one go, since [forget] can take the folder away in between.
    file.parent.createSync(recursive: true);
    part.renameSync(file.path);
    final media = GatedFile(file, format, size: size);
    _kept[name] = (media: media, bytes: bytes);
    await _makeRoom(keeping: name);
    return media;
  }

  /// Deletes what [server] made us load, or only what its [chat] did.
  Future<void> forget(String server, {String? chat}) async {
    await isReady;
    final folder = _folderOf(server, chat);
    _kept.removeWhere((name, _) => name.startsWith('$folder/'));
    final files = Directory('${directory.path}/$folder');
    if (!files.existsSync()) return;
    // The chat can load its next file before these are deleted.
    final leaving = Directory('${directory.path}/leaving')..createSync();
    final moved = files.renameSync('${leaving.path}/${_nextPart++}');
    await moved.delete(recursive: true);
  }

  Future<void> _makeRoom({required String keeping}) async {
    var total = _kept.values.fold(0, (sum, kept) => sum + kept.bytes);
    final oldest = Queue.of(_kept.keys);
    while (total > mostBytes && oldest.isNotEmpty) {
      final name = oldest.removeFirst();
      if (name != keeping) total -= await _delete(name);
    }
  }

  /// Returns how many bytes that frees.
  Future<int> _delete(String name) async {
    final kept = _kept.remove(name);
    if (kept == null) return 0;
    if (kept.media.file.existsSync()) await kept.media.file.delete();
    return kept.bytes;
  }

  Future<void> _readFolder() async {
    if (!directory.existsSync()) return;
    final found = <({String name, GatedFile media, FileStat stat})>[];
    await for (final server in directory.list()) {
      if (server is! Directory) continue;
      await for (final chat in server.list()) {
        if (chat is Directory) await chat.delete(recursive: true);
      }
    }
    await for (final entry in directory.list(recursive: true)) {
      if (entry is! File) continue;
      final segments = entry.uri.pathSegments;
      final [name, ...measured, type] = segments.last.split('.');
      final format = MediaFormat.values.asNameMap()[type];
      if (format == null) {
        // The system can clear the folder while we read it.
        if (entry.existsSync()) entry.deleteSync();
        continue;
      }
      found.add((
        name: '${segments[segments.length - 2]}/$name',
        media: GatedFile(entry, format, size: _sizeIn(measured)),
        stat: entry.statSync(),
      ));
    }
    found.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
    for (final (:name, :media, :stat) in found) {
      _kept[name] = (media: media, bytes: stat.size);
    }
  }

  static Size? _sizeIn(List<String> measured) =>
      switch (measured.firstOrNull?.split('x').map(double.tryParse).toList()) {
        [final width?, final height?] => Size(width, height),
        _ => null,
      };

  String _nameOf(MediaKey key) =>
      '${_folderOf(key.server, key.chat)}/${_hash(key.address)}';

  String _folderOf(String server, String? chat) =>
      chat == null ? _hash(server) : '${_hash(server)}/${_hash(chat)}';

  String _hash(String text) => '${sha256.convert(utf8.encode(text))}';
}
