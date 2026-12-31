import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/media/cleaning/clean_file.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/slashes.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:path/path.dart' as p;

/// The draft of every chat. Only a chat whose messages are saved has its draft
/// on the disk.
final class Drafts {
  /// Takes back what was on its way when the app ended, and deletes the files
  /// in [_attachments] that no draft uses.
  new open(this._values, this._attachments) {
    for (final server in _values.servers.toList()) {
      for (final chat in _values.chatsOf(server).toList()) {
        for (final sent in _outgoing(server, chat).value.reversed) {
          giveBack(server, chat, sent.attachments, sent, isKept: true);
        }
      }
    }
    _deleteUnusedCopies();
  }

  final ValueStore _values;
  final Directory _attachments;
  final Map<(String, CaseFolded), Draft> _unsaved = {};

  /// Counts how often we changed a draft that a composer may show.
  ValueListenable<int> get changes => _changes;
  final ValueNotifier<int> _changes = ValueNotifier(0);

  /// The chat that the reader wrote in last.
  (String, CaseFolded)? _last;

  final Map<(String, CaseFolded), ValueNotifier<bool>> _waiting = {};

  /// Whether there is something to send in the draft of a chat. It tells when
  /// that begins or ends, not for every key.
  ValueListenable<bool> isWaiting(String server, CaseFolded chat) =>
      _waiting[(server, chat)] ??= ValueNotifier(read(server, chat).hasContent);

  void _updateWaiting(String server, CaseFolded chat) =>
      _waiting[(server, chat)]?.value = read(server, chat).hasContent;

  Draft read(String server, CaseFolded chat) {
    final draft = _unsaved[(server, chat)] ?? _saved(server, chat);
    return Draft(
      text: draft.text,
      later: draft.later,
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
    _updateWaiting(server, chat);
  }

  /// Call this when the reader pauses or leaves, not for every key, and at once
  /// when a chat may no longer be saved.
  void write(
    String server,
    CaseFolded chat,
    Draft draft, {
    required bool isKept,
  }) {
    if (!_values.of(Setting.servers).value.contains(server)) return;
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
    if (!_saved(server, chat).isEmpty || !toSave.isEmpty) {
      _values.of(Setting.draft, server: server, chat: chat).value = toSave;
    }
    _updateWaiting(server, chat);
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
      final renamed = draft.renamed(before, to, fold);
      if (!identical(renamed, draft)) {
        _put(
          server,
          chat,
          renamed,
          isKept: !_unsaved.containsKey((server, chat)),
        );
      }
    }
    for (final chat in [..._values.chatsOf(server)]) {
      final outgoing = _outgoing(server, chat);
      outgoing.value = [
        for (final sent in outgoing.value) sent.renamed(before, to, fold),
      ];
    }
    if (before == after) return;
    final (sentBefore, sentThere) = (
      _outgoing(server, before).value,
      _outgoing(server, after).value,
    );
    _outgoing(server, before).value = const [];
    final (moved, there) = (read(server, before), read(server, after));
    final isKept = [
      before,
      after,
    ].every((chat) => _unsaved[(server, chat)]?.isEmpty ?? true);
    _put(server, before, const Draft(), isKept: true);
    _values.renameChat(server, before, after);
    _outgoing(server, after).value = [...sentBefore, ...sentThere];
    if (moved.isEmpty) return;
    final (older, newer) = _last == (server, after)
        ? (moved, there)
        : (there, moved);
    if (_last == (server, before)) _last = (server, after);
    _put(server, after, _merged(older, newer), isKept: isKept);
  }

  static Draft _merged(Draft older, Draft newer) {
    final isOlderForAll = older.answered?.readers == null;
    final isNewerForAll = newer.answered?.readers == null;
    final command = [newer.text, older.text].firstWhereOrNull(isCommand);
    final words = joinTyped([
      for (final text in [older.text, older.later, newer.text, newer.later])
        if (!isCommand(text)) text,
    ]);
    return Draft(
      text: command ?? words,
      later: command == null ? '' : words,
      answered: isOlderForAll && !isNewerForAll
          ? newer.answered
          : older.answered ?? newer.answered,
      attachments: [...older.attachments, ...newer.attachments],
    );
  }

  ValueNotifier<List<Draft>> _outgoing(String server, CaseFolded chat) =>
      _values.of(Setting.outgoing, server: server, chat: chat);

  /// Keeps [sent] until [forget] or [giveBack], since its files take a while.
  void send(
    String server,
    CaseFolded chat,
    Draft sent, {
    required bool isKept,
  }) {
    if (!isKept) return;
    final outgoing = _outgoing(server, chat);
    outgoing.value = [...outgoing.value, sent];
  }

  /// The chat has the message with these [files] now.
  void forget(String server, CaseFolded chat, List<String> files) {
    _stopKeeping(server, chat, files);
    files.forEach(delete);
  }

  /// Puts [left] of the message with these [files] before what the reader wrote
  /// in the chat since. When it [comesLater], an earlier message is in the
  /// draft already, and stays before it.
  void giveBack(
    String server,
    CaseFolded chat,
    List<String> files,
    Draft left, {
    required bool isKept,
    bool comesLater = false,
  }) {
    _stopKeeping(server, chat, files);
    final since = read(server, chat);
    _change(
      server,
      chat,
      comesLater ? _merged(since, left) : _merged(left, since),
      isKept: isKept,
    );
  }

  /// Puts [more] after what the reader wrote in the chat.
  void add(
    String server,
    CaseFolded chat,
    Draft more, {
    required bool isKept,
  }) =>
      _change(server, chat, _merged(read(server, chat), more), isKept: isKept);

  void _change(
    String server,
    CaseFolded chat,
    Draft draft, {
    required bool isKept,
  }) {
    if (!_values.of(Setting.servers).value.contains(server)) return;
    _put(
      server,
      chat,
      draft,
      isKept: isKept && (_unsaved[(server, chat)]?.isEmpty ?? true),
    );
    _changes.value++;
  }

  void _stopKeeping(String server, CaseFolded chat, List<String> files) {
    final outgoing = _outgoing(server, chat);
    outgoing.value = [
      for (final other in outgoing.value)
        if (!listEquals(other.attachments, files)) other,
    ];
  }

  /// Deletes the files of every draft on [server]. The texts stay.
  void deleteFiles(String server) {
    for (final place in {
      ..._values.chatsOf(server),
      for (final (owner, place) in _unsaved.keys)
        if (owner == server) place,
    }) {
      final draft = _unsaved[(server, place)] ?? _saved(server, place);
      if (draft.attachments.isEmpty) continue;
      draft.attachments.forEach(delete);
      _put(
        server,
        place,
        Draft(text: draft.text, later: draft.later, answered: draft.answered),
        isKept: !_unsaved.containsKey((server, place)),
      );
    }
    _changes.value++;
  }

  /// Moves a file in here that was copied for us, cleans it, and returns
  /// what to keep in the draft. Without a [name] it goes by the one it has.
  ///
  /// Throws a [FileSystemException] without enough room.
  Future<String> attach(File picked, {String? name}) async {
    await _attachments.create(recursive: true);
    final folder = await _attachments.createTemp();
    String pathOf(String name, MediaFormat? format) =>
        p.join(folder.path, safeFileName(name, format));
    var isDone = false;
    try {
      final file = await _move(
        picked,
        pathOf(name ?? p.basename(picked.path), null),
      );
      await _deleteEmptied(picked.parent);
      // iOS moves the folders of an app when it is updated.
      var attachment = p.relative(file.path, from: _attachments.path);
      try {
        final format = await cleanFile(file);
        final clean = await file.rename(pathOf(p.basename(file.path), format));
        final name = '$_cleanFolder${p.basename(folder.path)}';
        await folder.rename(p.join(_attachments.path, name));
        attachment = p.join(name, p.basename(clean.path));
      } on UncleanFile {
        // The reader can still save it, since it can be the only copy.
      }
      isDone = true;
      return attachment;
    } finally {
      if (!isDone) await folder.delete(recursive: true);
    }
  }

  /// How the folders start whose file tells nothing about the reader.
  static const _cleanFolder = 'clean-';

  /// Whether [attachment] may leave the phone.
  bool isClean(String attachment) => attachment.startsWith(_cleanFolder);

  static Future<void> _deleteEmptied(Directory folder) async {
    if (!p.basename(folder.path).startsWith(copyFolder)) return;
    try {
      await folder.delete();
    } on FileSystemException {
      // More files wait in it.
    }
  }

  static Future<File> _move(File picked, String path) async {
    try {
      return await picked.rename(path);
    } on FileSystemException {
      final copy = await picked.copy(path);
      await picked.delete();
      return copy;
    }
  }

  File fileOf(String attachment) => File(p.join(_attachments.path, attachment));

  /// The same as [forgetServer], for one chat.
  void forgetChat(String server, CaseFolded chat) {
    _unsaved[(server, chat)]?.attachments.forEach(delete);
    _saved(server, chat).attachments.forEach(delete);
    _put(server, chat, const Draft(), isKept: true);
  }

  /// Deletes the attachments of a server. The store deletes the drafts
  /// themselves with the other values, so this can be repeated until then.
  void forgetServer(String server) {
    for (final (owner, chat) in _unsaved.keys.toList()) {
      if (owner == server) {
        _unsaved.remove((owner, chat))!.attachments.forEach(delete);
      }
    }
    _attachmentsOf(server).forEach(delete);
  }

  Draft _saved(String server, CaseFolded chat) =>
      _values.of(Setting.draft, server: server, chat: chat).value;

  Iterable<String> _attachmentsOf(String server) => _values
      .chatsOf(server)
      .expand(
        (chat) => [_saved(server, chat), ..._outgoing(server, chat).value],
      )
      .expand((draft) => draft.attachments);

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

  /// The reader does not want to send [attachment] any more.
  void delete(String attachment) {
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
