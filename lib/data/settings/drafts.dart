import 'dart:io';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:path/path.dart' as p;

/// The draft of every chat. Only a chat whose messages are saved has its draft
/// on the disk.
final class Drafts {
  /// Deletes the copies in [_attachments] that no draft uses.
  new open(this._values, this._attachments) {
    _deleteUnusedCopies();
  }

  final ValueStore _values;
  final Directory _attachments;
  final Map<(String, CaseFolded), Draft> _unsaved = {};

  Draft read(String server, CaseFolded chat) {
    final draft = _unsaved[(server, chat)] ?? _saved(server, chat);
    return Draft(
      text: draft.text,
      replyTo: draft.replyTo,
      attachments: [
        for (final attachment in draft.attachments)
          if (fileOf(attachment).existsSync()) attachment,
      ],
    );
  }

  /// Call this when the reader pauses or leaves, not for every key, and at once
  /// when a chat may no longer be saved. Its attachments then have to be picked
  /// again.
  void write(
    String server,
    CaseFolded chat,
    Draft draft, {
    required bool isKept,
  }) {
    // The last draft of a chat can come after its server was forgotten.
    if (!_values.of(Setting.servers).value.contains(server)) return;
    final saved = _saved(server, chat);
    if (isKept) {
      _unsaved.remove((server, chat));
    } else {
      [...saved.attachments, ...draft.attachments].forEach(_deleteCopy);
      _unsaved[(server, chat)] = draft;
    }
    final toSave = isKept ? draft : const Draft();
    if (saved.isEmpty && toSave.isEmpty) return;
    _values.of(Setting.draft, server: server, chat: chat).value = toSave;
  }

  /// Copies a picked file, which the system may delete at any time, and returns
  /// what to keep in the draft.
  Future<String> attach(File picked, {required bool isKept}) async {
    if (!isKept) return picked.absolute.path;
    await _attachments.create(recursive: true);
    final folder = await _attachments.createTemp();
    final copy = await picked.copy(
      p.join(folder.path, p.basename(picked.path)),
    );
    // iOS moves the folders of an app when it is updated.
    return p.relative(copy.path, from: _attachments.path);
  }

  File fileOf(String attachment) => File(p.join(_attachments.path, attachment));

  /// Deletes the attachments of a server. The store deletes the drafts
  /// themselves with the other values, so this can be repeated until then.
  void forgetServer(String server) {
    _unsaved.removeWhere((chat, _) => chat.$1 == server);
    _attachmentsOf(server).forEach(_deleteCopy);
  }

  Draft _saved(String server, CaseFolded chat) =>
      _values.of(Setting.draft, server: server, chat: chat).value;

  Iterable<String> _attachmentsOf(String server) => _values
      .chatsOf(server)
      .expand((chat) => _saved(server, chat).attachments);

  void _deleteUnusedCopies() {
    // Without the drafts we cannot tell which files the reader still needs.
    if (_values.file.damaged != null || !_attachments.existsSync()) return;
    final used = _values.servers
        .expand(_attachmentsOf)
        .map(_copyFolderOf)
        .toSet();
    for (final entry in _attachments.listSync()) {
      final name = p.basename(entry.path);
      if (!used.contains(name)) entry.deleteSync(recursive: true);
    }
  }

  void _deleteCopy(String attachment) {
    final name = _copyFolderOf(attachment);
    if (name == null) return;
    final folder = Directory(p.join(_attachments.path, name));
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  }

  /// The folder of a copy we made, or null for a file of the reader.
  static String? _copyFolderOf(String attachment) =>
      switch (p.split(p.normalize(attachment))) {
        [final folder, _] when folder != '..' && !p.isAbsolute(attachment) =>
          folder,
        _ => null,
      };
}
