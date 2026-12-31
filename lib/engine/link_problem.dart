import 'package:meta/meta.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';

/// Why a server is not connected.
@immutable
sealed class LinkProblem {
  const new();
}

/// Nobody answered. We try again.
final class Unreachable extends LinkProblem {
  const new();
}

/// No network has such a host or port. We wait for another address.
final class BadAddress extends LinkProblem implements Exception {
  const new();
}

/// The server showed a certificate that the system does not trust and that the
/// reader did not accept. We sent nothing, and wait for the reader.
final class UntrustedCertificate extends LinkProblem implements Exception {
  const new({
    required this.id,
    required this.fingerprint,
    required this.subject,
    required this.issuer,
    required this.validFrom,
    required this.validUntil,
  });

  /// What to accept it by.
  final String id;

  /// Its SHA-256 in hexadecimal, for the reader to compare.
  final String fingerprint;
  final String subject;
  final String issuer;
  final DateTime validFrom;
  final DateTime validUntil;
}

/// We cannot read the password, so we do not connect without it.
final class PasswordMissing extends LinkProblem {
  const new(this.reason);

  final SecretProblem reason;
}

/// The login waits for something that only the reader or their device can give,
/// which goes to the server with a [CommandAnswerLogin].
final class LoginStepNeeded extends LinkProblem {
  const new(this.step);

  final LoginStep step;
}

/// The bouncer does not have this network, so we turned it off.
final class NetworkGone extends LinkProblem {
  const new();
}

/// The server did not let us in. We wait for the reader, except when the server
/// offered no login at all.
final class LoginFailed extends LinkProblem {
  const new(this.reason);

  final SaslFailure reason;
}
