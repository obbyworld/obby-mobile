import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/typed_command.dart';

/// What the reader sent in a chat since the app started, the newest first. It
/// never reaches the disk.
final class SentTexts {
  static const _most = 100;
  static final _services = RegExp(r'serv(?:@|$)', caseSensitive: false);

  /// It goes when the server is forgotten.
  static final Expando<Map<CaseFolded, List<String>>> _all = Expando();

  static List<String> of(Session session, String chat) =>
      (_all[session] ??= {})[session.fold(chat)] ??= [];

  static void add(Session session, String chat, String text) {
    final sent = of(session, chat);
    if (sent.firstOrNull == text ||
        canHoldSecret(text) ||
        _services.hasMatch(chat)) {
      return;
    }
    sent.insert(0, text);
    if (sent.length > _most) sent.removeLast();
  }
}
