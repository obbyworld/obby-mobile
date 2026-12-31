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
    required Iterable<SavedMessage> saved,
    required this._waiting,
    required this._applyEdit,
    required this._isPage,
  }) {
    for (final SavedMessage(:id, :message) in saved) {
      _byId[id] = _Entry(message, id);
    }
    _unmatched.addAll(_byId.values);
    for (final entry in _unmatched) {
      if (entry.message.msgid case final msgid?) _byMsgid[msgid] = entry;
    }
  }

  final Iterable<ModelChangeMessageEdited> _waiting;
  final ApplyEdit _applyEdit;

  /// The messages and edits are the server's answer to a request for history.
  final bool _isPage;
  final Map<int, _Entry> _byId = {};
  final Map<String, _Entry> _byMsgid = {};

  /// The saved messages that no arriving message was a copy of so far.
  final List<_Entry> _unmatched = [];

  final List<_Entry> _added = [];
  final Set<_Entry> _edited = {};
  final Set<int> _renewed = {};
  final List<ModelChangeMessageEdited> _stillWaiting = [];

  /// A copy has to get the id it comes with.
  List<({ChatMessage message, int? id})> get added => [
    for (final entry in _added) (message: entry.message, id: entry.copiedId),
  ];

  List<SavedMessage> get edited => [
    for (final entry in _edited)
      SavedMessage(id: entry.id!, message: entry.message),
  ];

  /// The ids of the [edited] ones that are the server's own copy now.
  Set<int> get renewed => _renewed;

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

  void add(ChatMessage message, {int? id}) =>
      _add(message, _byId[id] ?? _copyOf(message), id: id);

  /// Puts the server's own copy in the place of what a push brought. It was
  /// announced then, so one that we do not have counts as an old one.
  void replace(Replacement replacement) {
    final (:key, :message) = replacement;
    final pushed = [
      ..._byId.values,
      ..._added,
    ].where((it) => it.message.pushed && it.message.key == key).firstOrNull;
    _add(
      pushed == null
          ? ChatMessage.fromJson({...message.toJson(), 'historical': true})
          : message,
      pushed,
    );
  }

  void _add(ChatMessage message, _Entry? copied, {int? id}) {
    final msgid = message.msgid;
    final known = _byMsgid[msgid] ?? copied;
    _unmatched.remove(known);
    final isRenewed = known != null && _renews(known.message, message);
    if (known != null &&
        !isRenewed &&
        (msgid == null || known.message.msgid != null)) {
      if (message.redacted case final redacted?) {
        _replace(known, _withoutText(known.message, redacted));
      }
      return;
    }
    final entry = known ?? _Entry(message, null, copiedId: id);
    if (known == null) _added.add(entry);
    if (isRenewed && entry.id != null) _renewed.add(entry.id!);
    _replace(entry, _withoutText(message, message.redacted));
    if (msgid == null) return;
    _byMsgid[msgid] = entry;
    for (final waiting in _waiting) {
      if (waiting.msgid == msgid) _apply(entry, waiting.edit);
    }
  }

  void edit(ModelChangeMessageEdited change) {
    final entry = _byMsgid[change.msgid];
    if (entry == null) {
      _stillWaiting.add(change);
    } else if (!_isPage || entry.id == null || isRedaction(change.edit)) {
      _apply(entry, change.edit);
    }
  }

  /// Whether [message] is what the server has of a [known] one from a push. One
  /// that arrived encrypted never becomes one that did not.
  static bool _renews(ChatMessage known, ChatMessage message) =>
      known.pushed &&
      !message.pushed &&
      (known.encryption == null || message.encryption != null);

  /// Without a msgid on both sides, only what they say can tell a replayed
  /// message from a new one. Two live messages can be the same on purpose.
  _Entry? _copyOf(ChatMessage message) => _unmatched
      .where(
        (known) =>
            (known.message.msgid == null || message.msgid == null) &&
            (_isPage || known.message.historical || message.historical) &&
            _isSame(known.message, message),
      )
      .firstOrNull;

  void _apply(_Entry entry, MessageEdit edit) {
    final edited = _applyEdit(entry.message, edit);
    _replace(entry, _withoutText(edited, edited.redacted));
  }

  void _replace(_Entry entry, ChatMessage message) {
    if (entry.message.redacted != null) return;
    entry.message = message;
    if (entry.id != null) _edited.add(entry);
  }
}

class _Entry {
  new(this.message, this.id, {this.copiedId});

  ChatMessage message;
  final int? copiedId;

  /// Null for a message that is not in the database yet.
  final int? id;
}

bool _isSame(ChatMessage known, ChatMessage message) =>
    known.key.timeMs == message.key.timeMs &&
    known.sender == message.sender &&
    (known.text == message.text || known.redacted != null) &&
    '${known.kind.toJson()}' == '${message.kind.toJson()}';

/// The engine keeps the text of a deleted message, and the disk may not. We
/// name what stays, so a field the engine adds later is left out.
ChatMessage _withoutText(ChatMessage message, Redaction? redacted) =>
    redacted == null
    ? message
    : ChatMessage(
        key: message.key,
        msgid: message.msgid,
        sender: message.sender,
        kind: message.kind,
        text: '',
        account: message.account,
        username: message.username,
        host: message.host,
        context: message.context,
        recipient: message.recipient,
        mentionsMe: message.mentionsMe,
        ignored: message.ignored,
        tags: const {},
        historical: message.historical,
        own: message.own,
        pushed: message.pushed,
        replyTo: message.replyTo,
        reactions: const {},
        redacted: redacted,
      );
