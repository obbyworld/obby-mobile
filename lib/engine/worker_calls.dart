import 'dart:isolate';

import 'package:meta/meta.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';

/// What the worker does for us, besides the engine's own commands.
@immutable
sealed class WorkerCall {
  const new();
}

/// Makes a server known, with its saved chats, or changes its settings. They
/// apply from the next connection on.
final class SetUp extends WorkerCall {
  const new({
    required this.server,
    required this.network,
    required this.endpoint,
    required this.config,
    required this.channels,
    required this.casemapping,
    required this.channelPrefixes,
    required this.encryptionKeys,
  });

  final String server;
  final NetworkKey network;
  final Endpoint endpoint;
  final Config config;

  /// The channels to join and the key of each that has one.
  final Map<String, String?> channels;
  final String casemapping;
  final String channelPrefixes;

  /// The stored keys as JSON, or null when they cannot be read.
  final String? encryptionKeys;
}

final class Connect extends WorkerCall {
  const new(this.server);

  final String server;
}

final class Send extends WorkerCall {
  const new(this.server, this.command);

  final String server;
  final Command command;
}

/// Leaves a server, and answers once all of it is saved.
final class Remove extends WorkerCall {
  const new(this.server, this.done);

  final String server;
  final SendPort done;
}

/// The app woke up or the network changed.
final class CheckLinks extends WorkerCall {
  const new();
}

final class KeepHistory extends WorkerCall {
  const new({required this.isOn});

  final bool isOn;
}

/// Answers with what the engine knows, or with null for an unknown server.
sealed class Read<T extends Object> extends WorkerCall {
  const new(this.server, this.answer);

  final String server;
  final SendPort answer;

  T? from(ObbyClient client);
}

final class ReadState extends Read<ClientState> {
  const new(super.server, super.answer);

  @override
  ClientState from(ObbyClient client) => client.state();
}

final class ReadTargets extends Read<List<TargetSummary>> {
  const new(super.server, super.answer);

  @override
  List<TargetSummary> from(ObbyClient client) => client.targets();
}

final class ReadMembers extends Read<List<Member>> {
  const new(super.server, super.answer, this.channel);

  final String channel;

  @override
  List<Member> from(ObbyClient client) => client.members(channel);
}

final class ReadPerson extends Read<Person> {
  const new(super.server, super.answer, this.nick);

  final String nick;

  @override
  Person? from(ObbyClient client) => client.person(nick);
}

final class ReadSafetyNumber extends Read<String> {
  const new(super.server, super.answer);

  @override
  String? from(ObbyClient client) => client.safetyNumber;
}

/// What the worker tells us about a server.
@immutable
sealed class WorkerReport {
  const new(this.server);

  final String server;
}

/// Everything that came from one input.
final class Happened extends WorkerReport {
  const new(super.server, this.account, this.events);

  /// Who we are there, since the reader can change the account meanwhile.
  final String account;
  final List<ObbyEvent> events;
}

/// The engine took the encryption keys, or has refused them in an event before
/// this.
final class KeysLoaded extends WorkerReport {
  const new(super.server);
}

/// The link opened, closed, or could not open because of a [problem].
final class LinkChanged extends WorkerReport {
  const new(super.server, [this.problem]);

  final LinkProblem? problem;
}

/// The saved history changed.
final class HistorySaved extends WorkerReport {
  const new(super.server, this.changes);

  final List<ChatChanges> changes;
}

/// SQLite refused to save, with its result code, or works again.
final class SavingFailed extends WorkerReport {
  const new(super.server, this.code);

  final int? code;
}
