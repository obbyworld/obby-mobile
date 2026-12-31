import 'package:collection/collection.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/engine/session.dart';

extension ExpectedEncryption on EncryptionState {
  /// Whether nothing we say here may leave as plain text. While somebody only
  /// offers to encrypt, the chat still is an open one.
  bool get isMeantEncrypted => switch (this) {
    EncryptionStateNone() || EncryptionStateOfferReceived() => false,
    EncryptionStateNegotiating() ||
    EncryptionStateEstablished() ||
    EncryptionStateKeyChanged() ||
    EncryptionStateStopped() => true,
  };
}

final _service = RegExp(
  r'^(?:\*.*|q|x|global|.*serv)(?:@.*)?$',
  caseSensitive: false,
);

/// Whether it takes logins, as the engine counts it, so that we never offer
/// again what it was told.
bool isService(String nick) => _service.hasMatch(nick);

extension Saying on Session {
  EncryptionState encryptionWith(String nick) =>
      targets.value
          .firstWhereOrNull((it) => fold(it.name) == fold(nick))
          ?.encryption ??
      const EncryptionStateNone();

  /// Why nothing private goes to [nick] before the reader decides something, or
  /// null when their lock can close without the reader.
  WithheldReason? undecidedWith(String nick) {
    if (keys.value.isBlocking) return .keysUnavailable;
    if (encryptionRequests.value[fold(nick)]?.isRefused ?? false) {
      return .notReady;
    }
    return switch (encryptionWith(nick)) {
      EncryptionStateKeyChanged() => .keyChanged,
      EncryptionStateStopped(:final reason) => switch (reason) {
        .sessionLost || .noResponse => null,
        .rejected ||
        .unsupportedVersion ||
        .unsupportedServer ||
        .notSeeded ||
        .keysUnavailable => .notReady,
      },
      EncryptionStateNone() ||
      EncryptionStateOfferReceived() ||
      EncryptionStateNegotiating() ||
      EncryptionStateEstablished() => null,
    };
  }

  /// Whether the reader sees that we encrypt what [nick] gets. That can end
  /// before a text is out, so such a text goes with `encryptedOnly`.
  bool showsEncrypted(String nick) => encryptionWith(nick).isMeantEncrypted;

  /// Whether a text to [nick] would leave as plain text now. After trouble with
  /// our keys nothing private does.
  Future<bool> sendsPlain(String nick) async =>
      !((await readTarget(nick))?.encryption.isMeantEncrypted ?? false) &&
      !keys.value.isBlocking;

  /// What says [text] in [chat]. An answer to a message that only some people
  /// read goes to the same people.
  CommandSend say(
    String chat,
    String text, {
    required Answered? answered,
    SendKind kind = .message,
    EncryptedFile? file,
  }) => CommandSend(
    id: Session.newId(),
    target: answered?.readers ?? chat,
    text: text,
    kind: kind,
    context: answered?.isWhisper ?? false ? chat : null,
    // The engine refuses a reply that the server cannot carry.
    replyTo: state.value.can.reply ? answered?.msgid : null,
    file: file,
    encryptedOnly: file != null || showsEncrypted(answered?.readers ?? chat)
        ? true
        : null,
  );
}
