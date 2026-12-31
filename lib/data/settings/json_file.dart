import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// One JSON object on the disk. Change [content], then call [save].
///
/// One isolate owns the file. A second one would write its own old content
/// over the changes of the first.
final class JsonFile {
  new _(this._file, this.content, {this.damaged});

  /// Reads the file at once, since the first screen needs it.
  ///
  /// A file that holds no JSON object is set aside as [damaged], and we keep
  /// one of those. Throws a [FileSystemException] when the system refuses to
  /// read it, as iOS does before the phone is first unlocked. Try again later
  /// in that case.
  factory open(File file) {
    if (!file.existsSync()) return JsonFile._(file, {});
    final bytes = file.readAsBytesSync();
    try {
      if (jsonDecode(utf8.decode(bytes)) case final Map<String, Object?> json) {
        return JsonFile._(file, json);
      }
    } on FormatException {
      // The file is set aside below, like one with JSON of another shape.
    }
    return JsonFile._(file, {}, damaged: file.renameSync(_asideOf(file).path));
  }

  final File _file;
  final Map<String, Object?> content;
  final File? damaged;

  /// Why the last change is not on the disk, or null when all is well.
  ValueListenable<FileSystemException?> get failure => _failure;
  final _failure = ValueNotifier<FileSystemException?>(null);

  bool _isChanged = false;
  Future<void>? _writing;

  /// Writes the content soon. Many calls in a row end in one or two writes.
  Future<void> save() {
    _isChanged = true;
    return _writing ??= _write();
  }

  /// A file we set aside still holds what was in it.
  Future<void> deleteDamaged() async {
    final aside = _asideOf(_file);
    if (aside.existsSync()) await aside.delete();
  }

  static File _asideOf(File file) => File('${file.path}.damaged');

  Future<void> _write() async {
    try {
      while (_isChanged) {
        _isChanged = false;
        _failure.value = await _writeOnce();
      }
    } finally {
      _writing = null;
    }
  }

  Future<FileSystemException?> _writeOnce() async {
    final draft = File('${_file.path}.new');
    try {
      await _file.parent.create(recursive: true);
      await draft.writeAsString(jsonEncode(content), flush: true);
      await draft.rename(_file.path);
      return null;
    } on FileSystemException catch (error) {
      return error;
    }
  }
}
