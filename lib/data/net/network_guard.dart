import 'dart:io';

/// Makes every HTTP client outside the gate fail, plugins and Flutter's own
/// image loader included.
///
/// An isolate starts without it, so every isolate and background entry point
/// calls this first.
void installNetworkGuard() => HttpOverrides.global = _NetworkGuard();

/// The one client that works while the guard is up, for the gate.
HttpClient newGateHttpClient() =>
    HttpOverrides.runWithHttpOverrides(HttpClient.new, _SystemHttp());

/// Code asked for its own HTTP client. The request belongs in the gate.
class UngatedRequestError extends Error {
  @override
  String toString() => 'UngatedRequestError: use the gate in lib/data/net';
}

class _NetworkGuard extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw UngatedRequestError();
}

class _SystemHttp extends HttpOverrides;
