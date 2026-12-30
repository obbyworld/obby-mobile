import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/engine/encryption.dart';

/// No server lets a channel start with a letter, so this only finds people.
final _services = RegExp(r'^([a-z]+serv|q|x|global)$');

/// Whether what is said in [chat] may be written to the disk.
///
/// Without the encryption keys any private chat may be an encrypted one, so
/// then none is written.
Keeping keepingFor(
  CaseFolded chat, {
  required bool keepsHistory,
  required EncryptedChats encrypted,
  required bool areKeysKnown,
  required String channelPrefixes,
  required CaseFolded Function(String name) fold,
}) {
  if (_services.hasMatch(chat) || encrypted.contains(chat, fold)) {
    return Keeping.never;
  }
  final isCertain =
      areKeysKnown || channelPrefixes.split('').any(chat.startsWith);
  return keepsHistory && isCertain ? Keeping.saved : Keeping.historyOff;
}
