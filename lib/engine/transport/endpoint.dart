import 'package:meta/meta.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// Where a server is, and how we may talk to it.
@immutable
final class Endpoint {
  const new({
    required this.host,
    required this.port,
    this.isSecure = true,
    this.webSocketPath = '',
    this.acceptedCertificate = '',
  });

  /// The saved address, or the encrypted one that the server's policy asked for
  /// in place of a plain one.
  factory of(ValueStore values, String server, {required DateTime now}) {
    T of<T extends Object>(Setting<T> setting) =>
        values.of(setting, server: server).value;
    final saved = Endpoint(
      host: of(Setting.host),
      port: of(Setting.port),
      isSecure: of(Setting.isSecure),
      webSocketPath: of(Setting.webSocketPath),
      acceptedCertificate: of(Setting.acceptedCertificate),
    );
    final hasPolicy =
        of(Setting.stsHost) == saved.host &&
        of(Setting.stsUntilMs) > now.millisecondsSinceEpoch;
    return hasPolicy ? saved.encryptedAt(of(Setting.stsPort)) : saved;
  }

  final String host;
  final int port;
  final bool isSecure;

  /// Empty for a connection without WebSocket.
  final String webSocketPath;

  /// The [certificateId] of a certificate the reader accepted, or empty.
  final String acceptedCertificate;

  /// Names one exact certificate at this address, so moving the server to
  /// another address asks again.
  String certificateId(String fingerprint) => '$host:$port $fingerprint';

  Endpoint encryptedAt(int port) => isSecure
      ? this
      : Endpoint(
          host: host,
          port: port,
          acceptedCertificate: acceptedCertificate,
        );
}
