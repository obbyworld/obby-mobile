/// A password, token or key.
///
/// Only the secret store, the transport and an upload may [reveal] it, and a
/// test checks that. It has no JSON, and printing it shows nothing.
final class Secret {
  const new(this._value);

  final String _value;

  String reveal() => _value;
}
