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

  /// The chat that the reader wrote in last.
  (String, CaseFolded)? _last;

  Draft read(String server, CaseFolded chat) {
    final draft = _unsaved[(server, chat)] ?? _saved(server, chat);
    return Draft(
      text: draft.text,
      answered: draft.answered,
      attachments: [
        for (final attachment in draft.attachments)
          if (fileOf(attachment).existsSync()) attachment,
      ],
    );
  }

  /// Call this for every change, which reaches the disk only with [write].
  void hold(String server, CaseFolded chat, Draft draft) {
    // The last draft of a chat can come after its server was forgotten.
    if (!_values.of(Setting.servers).value.contains(server)) return;
    _unsaved[_last = (server, chat)] = draft;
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
    if (!_values.of(Setting.servers).value.contains(server)) return;
    if (!isKept) {
      [
        ..._saved(server, chat).attachments,
        ...draft.attachments,
      ].forEach(_deleteCopy);
    }
    _put(server, chat, draft, isKept: isKept);
  }

  void _put(
    String server,
    CaseFolded chat,
    Draft draft, {
    required bool isKept,
  }) {
    if (isKept) {
      _unsaved.remove((server, chat));
    } else {
      _unsaved[(server, chat)] = draft;
    }
    final toSave = isKept ? draft : const Draft();
    if (_saved(server, chat).isEmpty && toSave.isEmpty) return;
    _values.of(Setting.draft, server: server, chat: chat).value = toSave;
  }

  /// Moves the values of a chat and its draft to a new name, and the answers
  /// that only this person reads. When both names have a draft, both stay, and
  /// the one that the reader writes now comes last. If one of them is for a few
  /// people only, both are.
  void renameChat(
    String server,
    String from,
    String to, {
    required CaseFolded Function(String name) fold,
  }) {
    final (before, after) = (fold(from), fold(to));
    for (final chat in {
      ..._values.chatsOf(server),
      for (final (owner, chat) in _unsaved.keys)
        if (owner == server) chat,
    }) {
      final draft = read(server, chat);
      if (draft.answered case (:final msgid, :final readers?, :final isWhisper)
          when fold(readers) == before) {
        _put(
          server,
          chat,
          Draft(
            text: draft.text,
            answered: (msgid: msgid, readers: to, isWhisper: isWhisper),
            attachments: draft.attachments,
          ),
          isKept: !_unsaved.containsKey((server, chat)),
        );
      }
    }
    if (before == after) return;
    final (moved, there) = (read(server, before), read(server, after));
    final isKept = [
      before,
      after,
    ].every((chat) => _unsaved[(server, chat)]?.isEmpty ?? true);
    _put(server, before, const Draft(), isKept: true);
    _values.renameChat(server, before, after);
    if (moved.isEmpty) return;
    final (older, newer) = _last == (server, after)
        ? (moved, there)
        : (there, moved);
    if (_last == (server, before)) _last = (server, after);
    final isOlderForAll = older.answered?.readers == null;
    final isNewerForAll = newer.answered?.readers == null;
    _put(
      server,
      after,
      Draft(
        text: _joined(older.text, newer.text),
        answered: isOlderForAll && !isNewerForAll
            ? newer.answered
            : older.answered ?? newer.answered,
        attachments: [...older.attachments, ...newer.attachments],
      ),
      isKept: isKept,
    );
  }

  /// A command with a password would go to the chat if a text came before it,
  /// and an older one would take the newer text along.
  static String _joined(String older, String newer) {
    bool isCommand(String text) => text.trimLeft().startsWith('/');
    if (older.isEmpty || newer.isNotEmpty && isCommand(older)) return newer;
    if (newer.isEmpty) return older;
    return isCommand(newer) ? '$newer\n$older' : '$older\n$newer';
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

  /// The same as [forgetServer], for one chat.
  void forgetChat(String server, CaseFolded chat) {
    _unsaved.remove((server, chat));
    _saved(server, chat).attachments.forEach(_deleteCopy);
  }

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
