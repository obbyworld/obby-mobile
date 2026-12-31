import 'dart:io' show InternetAddress;
import 'dart:isolate';

import 'package:meta/meta.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/engine/chat_saver.dart' show SavingRules;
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
    required this.engine,
    required this.network,
    required this.isLoginKnown,
    required this.historyFrom,
    required this.endpoint,
    required this.config,
    required this.channels,
    required this.casemapping,
    required this.channelPrefixes,
    required this.encryptionKeys,
  });

  final String server;

  /// Says which reports are about this one. Another address or account is
  /// another network with chats of its own, so it gets an engine of its own.
  final int engine;
  final NetworkKey network;

  /// Whether this is the saved login. A new one gets no chats before the server
  /// took it.
  final bool isLoginKnown;

  /// Whose history [network] goes on with, unless it has one.
  final NetworkKey? historyFrom;

  /// Where the chats are now.
  NetworkKey get savedAt => isLoginKnown ? network : historyFrom ?? network;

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

/// Asks for a page of the history. The answer is the page once it is saved, why
/// there is none, or null when nobody is left to say so.
final class Ask extends WorkerCall {
  const new(this.server, this.answer, this.command);

  final String server;
  final SendPort answer;
  final CommandHistory command;
}

/// Gives the engine a private chat again that it forgot, and answers once it
/// has it.
final class Reopen extends WorkerCall {
  const new(this.server, this.nick, this.done);

  final String server;
  final String nick;
  final SendPort done;
}

/// Leaves a server, and answers once all of it is saved.
final class Remove extends WorkerCall {
  const new(this.server, this.quit, this.done);

  final String server;
  final CommandQuit quit;
  final SendPort done;
}

/// Answers once all that a server has said until now is saved.
final class FinishSaving extends WorkerCall {
  const new(this.server, this.done);

  final String server;
  final SendPort done;
}

/// The app woke up or the network changed.
final class CheckLinks extends WorkerCall {
  const new([this.only]);

  /// The one server to check, or null for all.
  final String? only;
}

final class ChangeRules extends WorkerCall {
  const new(this.rules);

  final SavingRules rules;
}

/// Answers with what [read] gets from the engine, or with null for an unknown
/// server.
final class Read<T extends Object> extends WorkerCall {
  const new(this.server, this.answer, this.read);

  final String server;
  final SendPort answer;

  /// Goes to another isolate with all it holds, which must not be a session.
  final T? Function(ObbyClient client) read;

  void answerFrom(ObbyClient? client) =>
      answer.send(client == null ? null : read(client));
}

/// What the worker tells us about one engine.
@immutable
sealed class WorkerReport {
  const new(this.engine);

  final int engine;
}

/// Everything that came from one input.
final class Happened extends WorkerReport {
  const new(super.engine, this.events);

  final List<ObbyEvent> events;
}

/// The engine took the encryption keys, or has refused them in an event before
/// this.
final class KeysLoaded extends WorkerReport {
  const new(super.engine);
}

/// The link opened, closed, or could not open because of a [problem].
final class LinkChanged extends WorkerReport {
  const new(super.engine, {this.problem, this.address, this.isSecure});

  final LinkProblem? problem;

  /// Whether the open link is encrypted, or null without one.
  final bool? isSecure;

  /// Where the server is, while the link is open.
  final InternetAddress? address;
}

/// The history changed.
final class HistorySaved extends WorkerReport {
  const new(super.engine, this.changes, this.diskResult);

  final List<ChatChanges> changes;

  /// SQLite's result code when the disk was asked to save something.
  final int? diskResult;
}
