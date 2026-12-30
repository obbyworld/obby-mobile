import 'dart:convert';

import 'package:obby_client/obby_client.dart' hide Secret;
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// Reads what a server needs to let us in.
///
/// With a problem the login is there without its password, so the server
/// refuses it instead of taking us for a guest and showing where we are.
Future<({Config config, SecretProblem? problem})> loginOf(
  String server,
  ValueStore values,
  SecretStore secrets,
) async {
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

  final account = of(Setting.account);
  final serverPassword = await read(.serverPassword);
  final password = account.isEmpty ? null : await read(.accountPassword);
  if (account.isNotEmpty && password == null) problem ??= .lost;
  final realName = of(Setting.realName);
  final bouncerNetwork = of(Setting.bouncerNetwork);
  return (
    config: Config(
      nick: of(Setting.nick),
      realname: realName.isEmpty ? null : realName,
      password: serverPassword,
      sasl: account.isEmpty
          ? null
          : SaslCredentialsPassword(
              username: account,
              password: password ?? '',
            ),
      bouncerNetwork: bouncerNetwork.isEmpty ? null : bouncerNetwork,
      allowInsecureLogin: of(Setting.allowsPlainText),
    ),
    problem: problem,
  );
}

/// The stored encryption keys of the account, as the engine reads them. A
/// server that never had any gets an empty store, which keys we cannot read
/// must never be taken for. The [unsaved] ones are newer than the stored ones.
Future<({String? keys, SecretProblem? problem})> encryptionKeysOf(
  String server,
  String account,
  SecretStore secrets, {
  required Secret? unsaved,
}) async {
  try {
    final id = SecretId(server, SecretKind.encryptionKeys, account);
    final saved = unsaved ?? await secrets.read(id);
    return (
      keys:
          saved?.reveal() ??
          jsonEncode(const SavedKeys(version: 1, peers: []).toJson()),
      problem: null,
    );
  } on SecretException catch (error) {
    return (keys: null, problem: error.problem);
  }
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
