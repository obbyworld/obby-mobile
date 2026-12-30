import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// The key of a server's history.
NetworkKey networkOf(ValueStore values, String server) {
  T of<T extends Object>(Setting<T> setting) =>
      values.of(setting, server: server).value;
  final host = of(Setting.host).toLowerCase();
  return (
    address: '$host:${of(Setting.port)}${of(Setting.webSocketPath)}',
    login: of(Setting.account),
    bouncerNetwork: of(Setting.bouncerNetwork),
  );
}

/// Deletes a server and all we keep for it.
///
/// The server stays on the list until the last step, so this can be repeated
/// after it was stopped or has failed. Close the connection first.
Future<void> forgetServer(
  String server, {
  required Iterable<HistoryStore> histories,
  required Drafts drafts,
  required SecretStore secrets,
  required ValueStore values,
}) async {
  final network = networkOf(values, server);
  final isShared = values
      .of(Setting.servers)
      .value
      .any((other) => other != server && networkOf(values, other) == network);
  if (!isShared) {
    for (final history in histories) {
      await history.write.clearServer(network);
    }
  }
  drafts.forgetServer(server);
  await secrets.forgetServer(server);
  await values.forgetServer(server);
}
