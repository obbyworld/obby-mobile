import 'package:obby_client/obby_client.dart' hide Secret;
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// Reads what a server needs to let us in.
///
/// With a problem the login is there without its password, so the server
/// refuses it instead of taking us for a guest and showing where we are.
///
/// An [account] with its [password] counts instead of the saved one. It is
/// empty for a guest.
Future<({Config config, SecretProblem? problem})> loginOf(
  String server,
  ValueStore values,
  SecretStore secrets, {
  String? account,
  Secret? password,
}) async {
  T of<T extends Object>(Setting<T> setting) =>
      values.of(setting, server: server).value;
  SecretProblem? problem;
  Future<String?> read(SecretKind kind) async {
    try {
      return (await secrets.read(SecretId(server, kind)))?.reveal();
    } on SecretException catch (error) {
      problem = error.problem;
      return null;
    }
  }

  final username = account ?? of(Setting.account);
  final serverPassword = await read(.serverPassword);
  final accountPassword = username.isEmpty
      ? null
      : password?.reveal() ?? await read(.accountPassword);
  if (username.isNotEmpty && accountPassword == null) problem ??= .lost;
  final realName = of(Setting.realName);
  final bouncerNetwork = of(Setting.bouncerNetwork);
  return (
    config: Config(
      nick: of(Setting.nick),
      realname: realName.isEmpty ? null : realName,
      password: serverPassword,
      sasl: username.isEmpty
          ? null
          : SaslCredentialsPassword(
              username: username,
              password: accountPassword ?? '',
            ),
      bouncerNetwork: bouncerNetwork.isEmpty ? null : bouncerNetwork,
      allowInsecureLogin: of(Setting.allowsPlainText),
    ),
    problem: problem,
  );
}

/// The channels to join and the key of each that has one.
Future<Map<String, String?>> channelsOf(
  String server,
  ValueStore values,
  SecretStore secrets,
) async {
  final names = values.of(Setting.joinedChannels, server: server).value;
  final casemapping = values.of(Setting.casemapping, server: server).value;
  Future<String?> keyOf(String name) async {
    final chat = ObbyClient.fold(name, casemapping: casemapping);
    try {
      final id = SecretId(server, SecretKind.channelKey, chat);
      return (await secrets.read(id))?.reveal();
    } on SecretException {
      // The server refuses us without the key, and then the reader enters it.
      return null;
    }
  }

  return Map.fromIterables(names, await Future.wait(names.map(keyOf)));
}
