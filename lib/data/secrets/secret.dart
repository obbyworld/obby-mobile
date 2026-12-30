/// A password, token or key.
///
/// Only the secret store and the transport may [reveal] it, and a test checks
/// that. It has no JSON, and printing it shows nothing.
final class Secret {
  const new(this._value);

  final String _value;

  String reveal() => _value;
}
