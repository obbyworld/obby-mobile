import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/engine/session.dart';

extension Saying on Session {
  /// What says [text] in [chat]. An answer to a message that only some people
  /// read goes to the same people.
  CommandSend say(
    String chat,
    String text, {
    required Answered? answered,
    SendKind kind = .message,
  }) => CommandSend(
    id: Session.newId(),
    target: answered?.readers ?? chat,
    text: text,
    kind: kind,
    context: answered?.isWhisper ?? false ? chat : null,
    // The engine refuses a reply that the server cannot carry.
    replyTo: state.value.can.reply ? answered?.msgid : null,
  );
}
