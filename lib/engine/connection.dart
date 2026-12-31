import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:obby_client/obby_client_async.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/saved_chats.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/engine/transport/link.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

/// One server in the worker: its engine, its link and what it has to save.
final class Connection {
  new(
    SetUp setUp,
    this._report, {
    required List<SavedTarget> chats,
    required int? caughtUpMs,
    required HistoryStore disk,
    required HistoryStore memory,
    required Set<CaseFolded> inMemory,
    required NetworkKey? missedOwner,
    required SavingRules rules,
    required String? keys,
  }) : engine = setUp.engine,
       network = setUp.network,
       _endpoint = setUp.endpoint,
       _historyFrom = setUp.isLoginKnown ? null : setUp.historyFrom,
       _driver = ObbyAsyncClient(setUp.config) {
    saver = ChatSaver(
      disk: disk,
      memory: memory,
      network: network,
      inMemory: inMemory,
      missedOwner: missedOwner,
      casemapping: setUp.casemapping,
      rules: rules,
      mayKeep: client.mayKeep,
      onSaved: (changes, diskResult) =>
          _report(HistorySaved(engine, changes, diskResult)),
    );
    _events = _driver.events.listen(_onEvents);
    _tellRules(rules);
    _loadKeys(keys);
    client.restore(chats, caughtUpMs: caughtUpMs);
    _caughtUpMs =
        caughtUpMs ??
        [
          for (final SavedTarget(:messages) in chats)
            for (final message in messages)
              if (!message.pushed) message.key.timeMs,
        ].fold(1, max);
    _markUnread();
  }

  final int engine;
  final NetworkKey network;
  late final ChatSaver saver;
  final void Function(WorkerReport report) _report;
  final ObbyAsyncClient _driver;
  late final StreamSubscription<List<ObbyEvent>> _events;

  ObbyClient get client => _driver.client;

  /// The keys as JSON, once the engine changed them.
  String? newestKeys;

  bool _areKeysKnown = false;

  /// Since when the engine has to ask who wrote to us. Each `restore` sets it,
  /// so the one of a single chat has to give it again.
  late int _caughtUpMs;

  /// When we joined each channel, by the clock of the server.
  final Map<String, int> _joinedAtMs = {};

  /// Who waits for the page with this id.
  final Map<int, SendPort> _asking = {};

  static const int _mostAtOnce = 8 * 1024;

  Endpoint _endpoint;
  bool _isLinked = false;
  NetworkKey? _historyFrom;
  Future<void> _hangingUp = Future.value();
  Timer? _retry;

  /// The attempt to connect that counts. An older one hangs up when it ends.
  Object? _attempt;

  void update(SetUp setUp) {
    _endpoint = setUp.endpoint;
    client.updateConfig(setUp.config);
    _driver.pump();
    final keys = setUp.encryptionKeys;
    if (keys != null && !_areKeysKnown) _loadKeys(keys);
  }

  /// Without the keys the engine refuses everything private, and the channels
  /// still work.
  void _loadKeys(String? saved) {
    client.loadKeys(saved ?? '');
    _areKeysKnown = true;
    _onEvents(client.pollEvents());
    _report(KeysLoaded(engine));
  }

  void changeRules(SavingRules rules) {
    final SavingRules(:ignored, :mentionWords) = saver.rules;
    saver.rules = rules;
    if (listEquals(rules.ignored, ignored) &&
        listEquals(rules.mentionWords, mentionWords)) {
      return;
    }
    _tellRules(rules);
    _markUnread();
  }

  void _markUnread() => saver.markUnread(nick: client.state().me.nick);

  void _tellRules(SavingRules rules) => _driver
    ..send(CommandSetIgnored(masks: rules.ignored))
    ..send(CommandSetHighlights(words: rules.mentionWords));

  void connect() {
    client.reconnectNow();
    _driver.pump();
  }

  void checkLink() => _driver.checkLink();

  void send(Command command) {
    if (command is CommandSend) saver.addSend(command);
    _driver.send(command);
    // A dead server never ends the link for us.
    if (command is CommandQuit) _hangUp();
  }

  Future<void> reopen(
    String nick, {
    required HistoryStore disk,
    required HistoryStore memory,
  }) async {
    if (_knows(nick)) return;
    final chat = await savedChatWith(
      nick,
      network: network,
      casemapping: saver.casemapping,
      disk: disk,
      memory: memory,
    );
    // They can have written while we were reading.
    if (!_knows(nick)) client.restore([chat], caughtUpMs: _caughtUpMs);
  }

  bool _knows(String nick) {
    String fold(String name) =>
        ObbyClient.fold(name, casemapping: saver.casemapping);
    return client.targets().any((it) => fold(it.name) == fold(nick));
  }

  void ask(CommandHistory command, SendPort answer) {
    _driver.send(command);
    _asking[command.id] = answer;
  }

  void _stopAsking() {
    for (final answer in _asking.values) {
      answer.send(null);
    }
    _asking.clear();
  }

  /// Ends when everything is saved.
  Future<void> close([CommandQuit quit = const CommandQuit()]) async {
    _stopTrying();
    if (_isLinked) _driver.send(quit);
    // The last events are still on their way to us and can hold new keys.
    await Future<void>.delayed(Duration.zero);
    unawaited(_events.cancel());
    _driver.close();
    // One of them can have asked for another attempt.
    _stopTrying();
    _stopAsking();
    await _hangingUp;
    await saver.close();
  }

  void _hangUp() {
    _stopTrying();
    if (!_isLinked) _report(LinkChanged(engine));
    _driver.detach();
  }

  void _stopTrying() {
    _attempt = null;
    _retry?.cancel();
  }

  Future<void> _dial() async {
    final attempt = _attempt = Object();
    final endpoint = _endpoint;
    LinkProblem? problem;
    Link? link;
    try {
      link = await Link.open(endpoint);
    } on LinkProblem catch (refused) {
      problem = refused;
    } on IOException {
      problem = const Unreachable();
    } on TimeoutException {
      problem = const Unreachable();
    }
    if (!identical(attempt, _attempt)) return await link?.close();
    _report(
      LinkChanged(
        engine,
        problem: problem,
        address: link?.address,
        isSecure: link == null ? null : endpoint.isSecure,
      ),
    );
    if (link != null) {
      _isLinked = true;
      _driver.attachStream(
        _paced(link.incoming),
        write: link.write,
        close: () {
          _isLinked = false;
          _hangingUp = link!.close();
          _report(LinkChanged(engine));
        },
        secure: endpoint.isSecure,
      );
      return;
    }
    if (problem is Unreachable) _driver.connectFailed();
  }

  /// Gives the other servers their turn after each part of a burst, and reads
  /// no further while a lot waits to be saved. The server then waits too, so
  /// its burst does not fill our memory.
  Stream<Uint8List> _paced(Stream<Uint8List> incoming) async* {
    await for (final chunk in incoming) {
      for (var at = 0; at < chunk.length; at += _mostAtOnce) {
        final end = min(at + _mostAtOnce, chunk.length);
        yield Uint8List.sublistView(chunk, at, end);
        await Future<void>.delayed(Duration.zero);
        await saver.hasRoom();
      }
    }
  }

  void _onEvents(List<ObbyEvent> events) {
    if (events.isEmpty) return;
    _report(Happened(engine, events));
    _held = null;
    events.forEach(_onEvent);
    if (events.any(_bringsChannel)) _startReading();
  }

  /// The names of the chats that the engine holds after this input.
  Set<String>? _held;

  bool _holds(String target) => (_held ??= {
    for (final TargetSummary(:name) in client.targets()) name,
  }).contains(target);

  static bool _bringsChannel(ObbyEvent event) => switch (event) {
    ObbyEventModelChanged(
      change: ModelChangeChannelJoined() ||
          ModelChangeReadMarkerMoved(readMarker: ReadMarkerNeverRead()),
    ) =>
      true,
    _ => false,
  };

  /// A channel we never read starts with what comes next, or all of its history
  /// would count as unread.
  void _startReading() {
    final ClientState(:caps, :me) = client.state();
    final serverTellsMarker =
        me.account != null &&
        caps.any((cap) => cap.name == 'draft/read-marker');
    for (final TargetSummary(:name, :isChannel, :readMarker)
        in client.targets()) {
      final isNew = switch (readMarker) {
        ReadMarkerNeverRead() => true,
        ReadMarkerNotTold() => !serverTellsMarker,
        ReadMarkerAt() => false,
      };
      if (!isChannel || !isNew) continue;
      final now = DateTime.now().millisecondsSinceEpoch;
      _driver.send(
        CommandMarkRead(target: name, atMs: _joinedAtMs[name] ?? now),
      );
    }
  }

  static const _profileKeys = [
    'display-name', 'avatar', 'color', 'status', 'pronouns', 'homepage', //
    'draft/emoji',
  ];
  bool _isSubscribed = false;

  /// The server tells us about others once we subscribe, and the engine repeats
  /// that on each connection. It never tells us about ourselves.
  void _readProfiles() {
    final ClientState(:caps, :me) = client.state();
    if (!caps.any((cap) => cap.name == 'draft/metadata-2')) return;
    if (!_isSubscribed) {
      _isSubscribed = true;
      _driver.send(const CommandSubscribeMetadata(keys: _profileKeys));
    }
    _driver.send(CommandFetchMetadata(targets: [me.nick]));
  }

  void _onEvent(ObbyEvent event) {
    switch (event) {
      case ObbyEventCaughtUp(:final atMs):
        _caughtUpMs = atMs;
        saver.saveCaughtUp(atMs);
      case ObbyEventReconnectAfter(:final afterMs):
        _attempt = null;
        _retry?.cancel();
        _retry = Timer(Duration(milliseconds: afterMs), _dial);
      case ObbyEventRegistered():
        _readProfiles();
        if (_historyFrom case final from?) {
          saver.takeHistory(from);
          _markUnread();
        }
        _historyFrom = null;
      case ObbyEventStsPolicy(:final port):
        if (port != null) _endpoint = _endpoint.encryptedAt(port);
      case ObbyEventIsupportToken(token: 'CASEMAPPING', :final value):
        saver.casemapping = value ?? '';
      case ObbyEventKeysChanged(:final saved):
        newestKeys = jsonEncode(saved.toJson());
        _areKeysKnown = true;
      case ObbyEventKeysRejected():
        _areKeysKnown = false;
      case ObbyEventModelChanged(:final change):
        _onChange(change);
      case ObbyEventHistoryPage(:final id):
        saver.addPage(event);
        if (_asking.remove(id) case final answer?) {
          saver.whenSaved(() => answer.send(event));
        }
      case ObbyEventHistoryFailed(:final id):
        _asking.remove(id)?.send(event);
      case ObbyEventEventsLost():
        _stopAsking();
      case ObbyEventHistoryGap():
        saver.addGap(event);
      case ObbyEventSendConfirmed(:final id):
        saver.confirmSend(id);
      case ObbyEventSendFailed(:final id, :final reason):
        saver.failSend(id, reason);
      case ObbyEventCapabilitiesAcknowledged() ||
          ObbyEventIsupportToken() ||
          ObbyEventLoggedIn() ||
          ObbyEventLoggedOut() ||
          ObbyEventLoginStep() ||
          ObbyEventSaslFailed() ||
          ObbyEventAccount() ||
          ObbyEventTwoFactor() ||
          ObbyEventPersistenceChanged() ||
          ObbyEventBouncerNetworkChanged() ||
          ObbyEventBouncerNetworkRemoved() ||
          ObbyEventNickInUse() ||
          ObbyEventLinkDead() ||
          ObbyEventAllowedCommandsChanged() ||
          ObbyEventBotsChanged() ||
          ObbyEventAuthToken() ||
          ObbyEventServicesChanged() ||
          ObbyEventPushRegistered() ||
          ObbyEventPushUnregistered() ||
          ObbyEventVoice() ||
          ObbyEventCallOfferNeeded() ||
          ObbyEventCallEnded() ||
          ObbyEventEncryptionChanged() ||
          ObbyEventMessageWithheld() ||
          ObbyEventTypingChanged() ||
          ObbyEventPresenceChanged() ||
          ObbyEventServerReply() ||
          ObbyEventMasksListed() ||
          ObbyEventChannelsListed() ||
          ObbyEventChannelListFailed() ||
          ObbyEventMessageOfTheDay() ||
          ObbyEventInviteLinks() ||
          ObbyEventNamedModesOffered() ||
          ObbyEventInvited() ||
          ObbyEventCommandRefused() ||
          ObbyEventLineRefused() ||
          ObbyEventRawLine() ||
          ObbyEventTagMessage():
    }
  }

  void _onChange(ModelChange change) {
    switch (change) {
      case ModelChangeMessageAdded(:final target, :final message):
        saver.addMessage(target, message);
      case ModelChangeMessageReplaced(
        :final target,
        :final key,
        :final message,
      ):
        saver.replaceMessage(target, (key: key, message: message));
      case ModelChangeMessageEdited():
        saver.addEdit(change);
      case ModelChangeReadMarkerMoved(:final target, :final readMarker):
        // Another device can read a chat that never came here.
        if (_holds(target)) saver.markRead(target, readMarker);
      case ModelChangeChannelRenamed(:final from, :final to) ||
          ModelChangeNickChanged(:final from, :final to):
        saver.renameChat(from, to);
      case ModelChangeChannelJoined(:final channel, :final atMs):
        if (atMs != null) _joinedAtMs[channel] = atMs;
      case ModelChangeChannelParted() ||
          ModelChangeMemberChanged() ||
          ModelChangeMemberLeft() ||
          ModelChangeMembersReset() ||
          ModelChangePersonChanged() ||
          ModelChangeChannelTopicChanged() ||
          ModelChangeChannelModesChanged() ||
          ModelChangeMetadataChanged() ||
          ModelChangeOurModesChanged() ||
          ModelChangeConversationForgotten() ||
          ModelChangeWhoisReceived():
    }
  }
}
