import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';

const _service = 'FILEHOST';

extension FileHostToken on Session {
  /// Asks the server for a token that its file host at [address] takes once.
  /// Returns null when it gave none.
  Future<Secret?> fileHostToken(String address) async {
    final (:worked, :event) = await ask(
      const CommandGenerateToken(service: _service),
      isDone: (event) => switch (event) {
        ObbyEventAuthToken(:final service, :final endpoint) =>
          service.toUpperCase() == _service &&
              (endpoint == null || _isSameHost(endpoint, address)),
        _ => false,
      },
      about: const ['TOKEN'],
    );
    return switch (event) {
      ObbyEventAuthToken(:final token) when worked => Secret(token),
      _ => null,
    };
  }

  static bool _isSameHost(String endpoint, String address) {
    final (one, other) = (Uri.tryParse(endpoint), Uri.parse(address));
    return one != null &&
        one.scheme == other.scheme &&
        one.host == other.host &&
        one.port == other.port;
  }
}
