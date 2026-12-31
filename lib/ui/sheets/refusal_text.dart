import 'package:obby_client/types.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Why the engine did not send what somebody asked for in a sheet.
String refusalText(Refusal reason, L10n l10n) => switch (reason) {
  RefusalInsecureLink() => l10n.accountNotEncrypted,
  RefusalNotOffered() => l10n.accountNotOffered,
  RefusalDisconnected() => l10n.channelsNotConnected,
  RefusalInvalid() ||
  RefusalTooLong() ||
  RefusalUnknownBotCommand() ||
  RefusalBotOption() ||
  RefusalKeysUnavailable() => l10n.accountInvalid,
};
