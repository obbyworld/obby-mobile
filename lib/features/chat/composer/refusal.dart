import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

final _error = RegExp(r'^[45]\d\d$');
final _betweenWords = RegExp(r'[\s,/]+');

/// Why a command did not work. An error that names nothing of the command can
/// be about something else.
typedef Refusal = ({String reason, bool namesCommand});

/// What [event] says against the command in [line], or null. Only some servers
/// name the command they refuse.
Refusal? refusalOf(ObbyEvent event, String line, L10n texts) {
  final words = line.toLowerCase().split(_betweenWords);
  bool isOurs(String command) =>
      line.toLowerCase().contains(command.toLowerCase());
  Refusal ours(String reason) => (reason: reason, namesCommand: true);
  return switch (event) {
    // Our nick comes first, and the text for people last.
    ObbyEventRawLine(
      message: RawMessage(:final command, params: [_, ...final params]),
    )
        when _error.hasMatch(command) =>
      (
        reason: shownName(params.join(': ')),
        namesCommand: params
            .take(params.length - 1)
            .any((it) => words.contains(it.toLowerCase())),
      ),
    ObbyEventServerReply(severity: .fail, :final command, :final text)
        when isOurs(command) =>
      ours(shownName(text)),
    ObbyEventMessageWithheld() => ours(texts.composerWithheldNotEncryptable),
    ObbyEventLineRefused() => ours(texts.composerInvalid),
    ObbyEventCommandRefused(:final command, :final reason)
        when isOurs(command.split('_').last) =>
      ours(switch (reason) {
        RefusalNotOffered() => texts.composerNotOffered,
        RefusalInvalid() || RefusalTooLong() => texts.composerInvalid,
        RefusalInsecureLink() => texts.composerInsecureLink,
        RefusalKeysUnavailable() => texts.composerWithheldKeysUnavailable,
      }),
    _ => null,
  };
}

String withheldReason(WithheldReason reason, L10n texts) => switch (reason) {
  .notReady => texts.composerWithheldNotReady,
  .keyChanged => texts.composerWithheldKeyChanged,
  .keysUnavailable => texts.composerWithheldKeysUnavailable,
  .tooLong || .notEncryptable => texts.composerWithheldNotEncryptable,
  .unconfirmed => texts.chatNotConfirmed,
};
