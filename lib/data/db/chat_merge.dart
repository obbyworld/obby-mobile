import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';

/// The engine's own way to apply an edit to a message.
typedef ApplyEdit = ChatMessage Function(ChatMessage message, MessageEdit edit);

bool isRedaction(MessageEdit edit) => switch (edit) {
  MessageEditRedact() => true,
  MessageEditReact() || MessageEditUnreact() || MessageEditPreview() => false,
};

/// Works out what a chat's rows become when new messages and edits arrive.
final class ChatMerge {
  new({
    required Iterable<SavedMessage> known,
    required Iterable<SavedMessage> knownWithoutId,
    required this._waiting,
    required this._applyEdit,
  }) : _replayable = [for (final row in knownWithoutId) row.message] {
    for (final SavedMessage(:id, :message) in known) {
      _byMsgid[message.msgid!] = _Entry(message, id);
    }
  }

  final List<ChatMessage> _replayable;
  final Iterable<ModelChangeMessageEdited> _waiting;
  final ApplyEdit _applyEdit;
  final Map<String, _Entry> _byMsgid = {};

  final List<_Entry> _added = [];
  final Set<_Entry> _edited = {};
  final List<ModelChangeMessageEdited> _stillWaiting = [];

  Iterable<ChatMessage> get added => _added.map((entry) => entry.message);

  List<SavedMessage> get edited => [
    for (final entry in _edited)
      SavedMessage(id: entry.id!, message: entry.message),
  ];

  List<ModelChangeMessageEdited> get stillWaiting =>
      List.unmodifiable(_stillWaiting);

  /// The deleted messages whose earlier edits may still quote their text.
  Set<String> get redactedWhileWaiting => {
    for (final waiting in _stillWaiting)
      if (isRedaction(waiting.edit)) waiting.msgid,
  };

  bool get removesText =>
      redactedWhileWaiting.isNotEmpty ||
      _edited.any((entry) => entry.message.redacted != null);

  bool isOwn(String? msgid) => _byMsgid[msgid]?.message.own ?? false;

  void add(ChatMessage message) {
    final msgid = message.msgid;
    final twin = _byMsgid[msgid];
    if (twin != null) {
      if (message.redacted != null) _replace(twin, _withoutText(message));
      return;
    }
    // Two live messages can be the same on purpose. A replayed one is a copy.
    if (msgid == null &&
        message.historical &&
        _replayable.any((known) => _isCopy(known, message))) {
      return;
    }
    final entry = _Entry(_withoutText(message), null);
    _added.add(entry);
    if (msgid == null) {
      _replayable.add(message);
      return;
    }
    _byMsgid[msgid] = entry;
    _waiting.where((waiting) => waiting.msgid == msgid).forEach(edit);
  }

  void edit(ModelChangeMessageEdited change) {
    final entry = _byMsgid[change.msgid];
    if (entry == null) {
      _stillWaiting.add(change);
      return;
    }
    _replace(entry, _withoutText(_applyEdit(entry.message, change.edit)));
  }

  void _replace(_Entry entry, ChatMessage message) {
    if (entry.message.redacted != null) return;
    entry.message = message;
    if (entry.id != null) _edited.add(entry);
  }
}

class _Entry {
  new(this.message, this.id);

  ChatMessage message;

  /// Null for a message that is not in the database yet.
  final int? id;
}

bool _isCopy(ChatMessage known, ChatMessage message) =>
    known.key.timeMs == message.key.timeMs &&
    known.sender == message.sender &&
    known.text == message.text &&
    known.kind.runtimeType == message.kind.runtimeType;

/// The engine keeps the text of a deleted message, and the disk may not. We
/// name what stays, so a field the engine adds later is left out.
ChatMessage _withoutText(ChatMessage message) => message.redacted == null
    ? message
    : ChatMessage(
        key: message.key,
        msgid: message.msgid,
        sender: message.sender,
        kind: message.kind,
        text: '',
        account: message.account,
        host: message.host,
        context: message.context,
        recipient: message.recipient,
        mentionsMe: message.mentionsMe,
        tags: const {},
        historical: message.historical,
        own: message.own,
        replyTo: message.replyTo,
        reactions: const {},
        redacted: message.redacted,
      );
