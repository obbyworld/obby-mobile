import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';

/// No server lets a channel start with a letter, so this only finds people.
final _services = RegExp(r'^([a-z]+serv|q|x|global)$');

/// Whether what is said in [chat] may be written to the disk.
Keeping keepingFor(CaseFolded chat, {required bool keepsHistory}) {
  if (_services.hasMatch(chat)) return Keeping.never;
  return keepsHistory ? Keeping.saved : Keeping.historyOff;
}
