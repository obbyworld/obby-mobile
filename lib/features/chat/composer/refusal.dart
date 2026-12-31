import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

final _error = RegExp(r'^[45]\d\d$');

/// Why the command in [line] did not work, or null when [event] says nothing
/// about it. Only some servers name the command they refuse.
String? refusalOf(ObbyEvent event, String line, L10n texts) {
  bool isOurs(String command) =>
      line.toLowerCase().contains(command.toLowerCase());
  return switch (event) {
    ObbyEventRawLine(message: RawMessage(:final command, :final params))
        when _error.hasMatch(command) =>
      shownName(params.skip(1).join(': ')),
    ObbyEventServerReply(severity: .fail, :final command, :final text)
        when isOurs(command) =>
      shownName(text),
    ObbyEventMessageWithheld() => texts.composerWithheldNotEncryptable,
    ObbyEventLineRefused() => texts.composerInvalid,
    ObbyEventCommandRefused(:final command, :final reason)
        when command == 'run_bot_command' || isOurs(command.split('_').last) =>
      reasonOf(reason, texts),
    _ => null,
  };
}

String reasonOf(Refusal reason, L10n texts) => switch (reason) {
  RefusalDisconnected() => texts.composerNotConnected,
  RefusalNotOffered() => texts.composerNotOffered,
  RefusalInvalid() ||
  RefusalTooLong() ||
  RefusalBotOption() => texts.composerInvalid,
  RefusalUnknownBotCommand() => texts.composerUnknownBotCommand,
  RefusalInsecureLink() => texts.composerInsecureLink,
  RefusalKeysUnavailable() => texts.composerWithheldKeysUnavailable,
};
