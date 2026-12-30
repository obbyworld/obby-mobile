import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/settings/json_file.dart';
import 'package:path/path.dart' as p;

/// What the reader wrote in a chat and has not sent.
@immutable
final class Draft {
  const new({this.text = '', this.replyTo, this.attachments = const []});

  final String text;

  /// The msgid of the message it answers.
  final String? replyTo;
  final List<File> attachments;

  bool get isEmpty => text.isEmpty && replyTo == null && attachments.isEmpty;
}

/// The draft of every chat. The drafts of encrypted chats and of services stay
/// in memory.
final class Drafts {
  /// Opens the drafts in [folder] and deletes the files none of them uses.
  new open(Directory folder)
    : this._(folder, JsonFile.open(File(p.join(folder.path, 'drafts.json'))));

  new _(this._folder, this.file) {
    _deleteUnusedFiles();
  }

  final Directory _folder;
  final JsonFile file;
  final Map<(String, String), Draft> _unsaved = {};

  Directory get _attachments => Directory(p.join(_folder.path, 'attachments'));

  Draft read(String server, String target) =>
      _unsaved[(server, target)] ??
      switch (_draftsOf(server)?[target]) {
        final Map<String, Object?> json => _fromJson(json),
        _ => const Draft(),
      };

  /// Call this when the reader pauses or leaves, not for every key.
  void write(String server, String target, Keeping keeping, Draft draft) {
    _unsaved.remove((server, target));
    _draftsOf(server)?.remove(target);
    if (!draft.isEmpty) {
      if (_mayKeep(keeping)) {
        _createDraftsOf(server)[target] = _toJson(draft);
      } else {
        _unsaved[(server, target)] = draft;
      }
    }
    unawaited(file.save());
  }

  /// Copies a picked file, which the system may delete at any time.
  Future<File> attach(File picked, Keeping keeping) async {
    if (!_mayKeep(keeping)) return picked;
    await _attachments.create(recursive: true);
    final folder = await _attachments.createTemp();
    return await picked.copy(p.join(folder.path, p.basename(picked.path)));
  }

  void forget(String server) {
    _unsaved.removeWhere((chat, _) => chat.$1 == server);
    _foldersUsedBy(server).forEach(_delete);
    file.content.remove(server);
    unawaited(file.save());
  }

  static bool _mayKeep(Keeping keeping) => switch (keeping) {
    Keeping.saved || Keeping.historyOff => true,
    Keeping.encrypted || Keeping.service => false,
  };

  Map<String, Object?>? _draftsOf(String server) =>
      switch (file.content[server]) {
        final Map<String, Object?> drafts => drafts,
        _ => null,
      };

  Map<String, Object?> _createDraftsOf(String server) =>
      _draftsOf(server) ?? (file.content[server] = <String, Object?>{});

  // iOS moves the folders of an app when it is updated, so we save the
  // attachments relative to ours.
  Map<String, Object?> _toJson(Draft draft) => {
    'text': draft.text,
    'reply_to': draft.replyTo,
    'attachments': [
      for (final attachment in draft.attachments)
        p.relative(attachment.path, from: _attachments.path),
    ],
  };

  Draft _fromJson(Map<String, Object?> json) => Draft(
    text: switch (json['text']) {
      final String text => text,
      _ => '',
    },
    replyTo: switch (json['reply_to']) {
      final String msgid => msgid,
      _ => null,
    },
    attachments: [
      if (json['attachments'] case final List<Object?> paths)
        for (final path in paths.whereType<String>())
          if (File(p.join(_attachments.path, path)) case final attachment
              when attachment.existsSync())
            attachment,
    ],
  );

  Set<String> _foldersUsedBy(String server) => {
    for (final draft in _draftsOf(server)?.values ?? const <Object?>[])
      if (draft is Map<String, Object?>)
        for (final attachment in _fromJson(draft).attachments)
          attachment.parent.path,
  };

  void _deleteUnusedFiles() {
    // Without the drafts we cannot tell which files the reader still needs.
    if (file.damaged != null || !_attachments.existsSync()) return;
    final used = file.content.keys.expand(_foldersUsedBy).toSet();
    _attachments
        .listSync()
        .map((folder) => folder.path)
        .where((path) => !used.contains(path))
        .forEach(_delete);
  }

  static void _delete(String folder) =>
      Directory(folder).deleteSync(recursive: true);
}
