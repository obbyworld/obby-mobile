import 'package:obby_client/types.dart';

/// What we know about the encryption keys of a server.
enum KeysStatus {
  loading,
  ready,

  /// The key store does not answer, as before the phone is first unlocked. We
  /// try again when the app wakes up.
  unavailable,

  /// We saved them and they are gone. Private messages stay refused until the
  /// reader agrees to a new identity, with [CommandResetEncryptionIdentity].
  lost,

  /// They are there and make no sense. The same command helps.
  damaged,

  /// A newer version of the app saved them, so an update helps.
  tooNew,

  /// The engine has them and the key store refused the last change, which a
  /// restart would undo.
  notSaved;

  /// Whether we know which chats are encrypted.
  bool get areKnown => this == ready || this == notSaved;
}

/// The private chats that were encrypted at any time since the app started.
final class EncryptedChats {
  final Set<String> _nicks = {};

  void follow(ObbyEvent event) {
    if (event case ObbyEventEncryptionChanged(:final nick, :final state)) {
      if (state is! EncryptionStateNone &&
          state is! EncryptionStateOfferReceived) {
        _nicks.add(nick);
      }
    } else if (event case ObbyEventModelChanged(
      change: ModelChangeMessageAdded(
        :final target,
        message: ChatMessage(encryption: MessageEncryption()),
      ),
    )) {
      _nicks.add(target);
    }
  }

  bool contains(CaseFolded chat, CaseFolded Function(String name) fold) =>
      _nicks.any((nick) => fold(nick) == chat);
}
