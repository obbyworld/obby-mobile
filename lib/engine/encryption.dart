import 'package:obby_client/types.dart';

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
