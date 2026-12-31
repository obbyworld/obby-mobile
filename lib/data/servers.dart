import 'package:drift/isolate.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// The key of a server's history.
NetworkKey networkOf(ValueStore values, String server) {
  T of<T extends Object>(Setting<T> setting) =>
      values.of(setting, server: server).value;
  return (
    address: addressOf(
      host: of(Setting.host),
      port: of(Setting.port),
      webSocketPath: of(Setting.webSocketPath),
    ),
    login: of(Setting.account),
    bouncerNetwork: of(Setting.bouncerNetwork),
  );
}

/// The name of a secret for the server as it is now. A login belongs to the
/// bouncer when it has one. Another address has none of them.
SecretId secretOf(
  ValueStore values,
  String server,
  SecretKind kind, {
  String? chat,
}) => SecretId(
  chat == null ? values.linkOwner(server) : server,
  kind,
  address: networkOf(values, server).address,
  chat: chat,
);

/// The networks we use of a bouncer.
List<String> networksOf(ValueStore values, String bouncer) => [
  for (final server in values.of(Setting.servers).value)
    if (values.of(Setting.bouncer, server: server).value == bouncer) server,
];

/// The guest whose history now belongs to the account of this server, or null
/// while another entry is still that guest.
NetworkKey? guestBefore(ValueStore values, String server) {
  final (:address, :login, :bouncerNetwork) = networkOf(values, server);
  final guest = (address: address, login: '', bouncerNetwork: bouncerNetwork);
  final isStillGuest = values
      .of(Setting.servers)
      .value
      .any((other) => networkOf(values, other) == guest);
  return login.isEmpty || isStillGuest ? null : guest;
}

String nameOfServer(ValueStore values, String server) {
  final name = values.of(Setting.serverName, server: server).value;
  return name.isEmpty ? values.of(Setting.host, server: server).value : name;
}

String addressOf({
  required String host,
  required int port,
  required String webSocketPath,
}) => '${host.toLowerCase()}:$port$webSocketPath';

bool _isShared(ValueStore values, String server, NetworkKey network) => values
    .of(Setting.servers)
    .value
    .any((other) => other != server && networkOf(values, other) == network);

/// Whether a server can take its saved chats along when it becomes [to]. They
/// stay when another server shows them too, or when [to] has some already.
Future<bool> canTakeHistory(
  String server,
  NetworkKey to, {
  required ValueStore values,
  required HistoryReader history,
}) async {
  final from = networkOf(values, server);
  return from != to &&
      !_isShared(values, server, from) &&
      await hasHistory(from, history) &&
      (await _chatsAt(to, history)).isEmpty;
}

/// Whether we can read any message saved there.
Future<bool> hasHistory(NetworkKey network, HistoryReader history) async =>
    (await _chatsAt(network, history)).any((chat) => chat.newestMs != null);

Future<List<ChatSummary>> _chatsAt(
  NetworkKey network,
  HistoryReader history,
) async {
  try {
    return await history.summaries(network);
  } on DriftRemoteException {
    return const [];
  }
}

/// Deletes a server and all we keep for it, with its saved chats in
/// [histories].
///
/// The server stays on the list until the last step, so this can be repeated
/// after it was stopped or has failed. Close the connection first.
Future<void> forgetServer(
  String server, {
  required Iterable<HistoryStore> histories,
  required Drafts drafts,
  required SecretStore secrets,
  required ValueStore values,
  required Gate gate,
}) async {
  await gate.forgetServer(server);
  final network = networkOf(values, server);
  if (!_isShared(values, server, network)) {
    for (final history in histories) {
      await history.write.clearServer(network);
    }
  }
  drafts.forgetServer(server);
  await secrets.forgetServer(server);
  await values.forgetServer(server);
}

/// Forgets a private chat that the reader closed. Returns false when something
/// of it is saved, or when another server may show it.
Future<bool> forgetChat(
  String server,
  ChatKey chat, {
  required HistoryStore disk,
  required Drafts drafts,
  required ValueStore values,
}) async {
  if (_isShared(values, server, chat.network)) return false;
  if (!await disk.write.dropEmptyChat(chat)) return false;
  drafts.forgetChat(server, chat.target);
  values.forgetChat(server, chat.target);
  _moveInLists(values, server, chat.target, null);
  return true;
}

typedef FoldName = CaseFolded Function(String name);

/// Keeps a channel for the next start.
void addChannel(
  ValueStore values,
  String server,
  String channel, {
  required FoldName fold,
}) {
  final joined = values.of(Setting.joinedChannels, server: server);
  if (joined.value.contains(channel)) return;
  final key = fold(channel);
  if (joined.value.any((name) => fold(name) == key)) return;
  joined.value = [...joined.value, channel];
}

void removeChannel(
  ValueStore values,
  String server,
  String channel, {
  required FoldName fold,
}) {
  final key = fold(channel);
  final joined = values.of(Setting.joinedChannels, server: server);
  joined.value = [
    for (final name in joined.value)
      if (fold(name) != key) name,
  ];
}

void renameChannel(
  ValueStore values,
  Drafts drafts,
  String server,
  String from,
  String to, {
  required FoldName fold,
}) {
  final before = fold(from);
  final joined = values.of(Setting.joinedChannels, server: server);
  joined.value = [
    for (final name in joined.value)
      if (fold(name) == before) to else name,
  ];
  renameChat(values, drafts, server, from, to, fold: fold);
}

/// Lets a chat keep its settings, its draft and its place in the lists. People
/// change their nicks all the time, and most of them are on none of these.
void renameChat(
  ValueStore values,
  Drafts drafts,
  String server,
  String oldName,
  String newName, {
  required FoldName fold,
}) {
  drafts.renameChat(server, oldName, newName, fold: fold);
  _moveInLists(values, server, fold(oldName), fold(newName));
}

/// Without [to], the chat leaves the lists.
void _moveInLists(
  ValueStore values,
  String server,
  CaseFolded from,
  CaseFolded? to,
) {
  final pinned = values.of(Setting.pinnedChats, server: server);
  if (pinned.value.contains(from)) {
    pinned.value = _replaced(pinned.value, from, to);
  }
  final tree = values.of(Setting.channelTree, server: server);
  if (tree.value.any((node) => node == from || _itemsOf(node).contains(from))) {
    tree.value = [
      for (final node in tree.value)
        if (node case final Map<Object?, Object?> folder)
          {...folder, 'items': _replaced(_itemsOf(folder), from, to)}
        else if (node == from)
          ?to
        else
          node,
    ];
  }
}

List<Object?> _itemsOf(Object? node) => switch (node) {
  {'items': final List<Object?> items} => items,
  _ => const [],
};

List<T> _replaced<T>(List<T> items, T before, T? after) => [
  for (final item in items)
    if (item == before) ?after else item,
];
