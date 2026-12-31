import 'package:obby_client/types.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Why the server did not log us in, and what the reader can do about it.
String loginFailure(L10n l10n, SaslFailure reason, {required bool usesToken}) =>
    switch (reason) {
      SaslFailure.rejected when usesToken => l10n.signInRejected,
      SaslFailure.rejected => l10n.loginRejected,
      SaslFailure.codeRejected => l10n.accountBadCode,
      SaslFailure.serverPasswordRejected => l10n.loginServerPasswordWrong,
      SaslFailure.accountRequired => l10n.loginRequired,
      SaslFailure.insecureLink => l10n.loginNotEncrypted,
      SaslFailure.notOffered ||
      SaslFailure.noSharedMechanism => l10n.loginNotOffered,
      SaslFailure.serverNotVerified => l10n.loginServerNotVerified,
      SaslFailure.tooLong ||
      SaslFailure.aborted ||
      SaslFailure.alreadyAuthenticated ||
      SaslFailure.unfinished ||
      SaslFailure.noRandomness => l10n.loginFailed,
    };
