import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:obby_client/obby_client_async.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/transport/endpoint.dart';
import 'package:obby_mobile/engine/transport/link.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

/// One server in the worker: its engine, its link and what it has to save.
final class Connection {
  new(SetUp setUp, List<SavedTarget> chats, this.saver, this._report)
    : network = setUp.network,
      _server = setUp.server,
      _endpoint = setUp.endpoint,
      _driver = ObbyAsyncClient(setUp.config) {
    _events = _driver.events.listen(_onEvents);
    _loadKeys(setUp.encryptionKeys);
    for (final chat in chats) {
      _driver.client.restore([chat]);
    }
  }

  final NetworkKey network;
  final String _server;
  final ChatSaver saver;
  final void Function(WorkerReport report) _report;
  final ObbyAsyncClient _driver;
  late final StreamSubscription<List<ObbyEvent>> _events;

  static const int _mostAtOnce = 8 * 1024;

  Endpoint _endpoint;
  Link? _link;
  Timer? _retry;

  /// The attempt to connect that counts. An older one hangs up when it ends.
  Object? _attempt;

  /// The engine wants a link, so a change of the network is worth a new try.
  bool _isWanted = false;

  void update(SetUp setUp) {
    _endpoint = setUp.endpoint;
    _driver.client.updateConfig(setUp.config);
    _driver.pump();
    final keys = setUp.encryptionKeys;
    if (keys != null && !saver.areKeysKnown) _loadKeys(keys);
  }

  /// Without the keys the engine refuses everything private, and the channels
  /// still work.
  void _loadKeys(String? saved) {
    _driver.client.loadKeys(saved ?? '');
    // Which chats are encrypted has to be known before one of them is saved.
    saver.areKeysKnown = true;
    _onEvents(_driver.client.pollEvents());
    _report(KeysLoaded(_server));
  }

  void connect() {
    _driver.client.reconnectNow();
    _driver.pump();
  }

  void checkLink() {
    if (_link != null) {
      _driver.checkLink();
    } else if (_isWanted) {
      connect();
    }
  }

  void send(Command command) {
    if (command is CommandSend) saver.addSend(command);
    if (command is CommandQuit && _link == null) _stopTrying();
    _driver.send(command);
  }

  T? read<T extends Object>(Read<T> read) => read.from(_driver.client);

  /// Ends when everything is saved.
  Future<void> close() async {
    _stopTrying();
    if (_link != null) _driver.send(const CommandQuit());
    unawaited(_events.cancel());
    _driver.close();
    if (_link case final link?) _onLinkEnded(link);
    await saver.close();
  }

  void _stopTrying() {
    _isWanted = false;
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
    } on UntrustedCertificate catch (refused) {
      problem = refused;
    } on IOException {
      problem = const Unreachable();
    } on TimeoutException {
      problem = const Unreachable();
    }
    if (!identical(attempt, _attempt)) return link?.close();
    _report(LinkChanged(_server, problem));
    if (link != null) {
      _link = link;
      _driver.attach(_paced(link), link.write, secure: endpoint.isSecure);
    } else if (problem is Unreachable) {
      _isWanted = false;
      _driver.client.handleDisconnected();
      _driver.pump();
    }
  }

  /// Gives the other servers their turn after each part of a burst, and reads
  /// no further while a lot waits to be saved. The server then waits too, so
  /// its burst does not fill our memory.
  Stream<List<int>> _paced(Link link) async* {
    try {
      await for (final chunk in link.incoming) {
        for (final part in chunk.slices(_mostAtOnce)) {
          yield part;
          await Future<void>.delayed(Duration.zero);
          await saver.hasRoom();
        }
      }
    } finally {
      _onLinkEnded(link);
    }
  }

  void _onLinkEnded(Link link) {
    if (!identical(link, _link)) return;
    _link = null;
    link.close();
    _isWanted = false;
    _report(LinkChanged(_server));
  }

  void _onEvents(List<ObbyEvent> events) {
    if (events.isEmpty) return;
    _report(Happened(_server, network.login, events));
    for (final event in events) {
      saver.encrypted.follow(event);
      _onEvent(event);
    }
  }

  void _onEvent(ObbyEvent event) {
    switch (event) {
      case ObbyEventLinkDead():
        if (_link case final link?) _onLinkEnded(link);
        _driver.detach();
      case ObbyEventReconnectAfter(:final afterMs):
        _isWanted = true;
        _attempt = null;
        _retry?.cancel();
        _retry = Timer(Duration(milliseconds: afterMs), _dial);
      case ObbyEventStsPolicy(:final port):
        if (port != null) _endpoint = _endpoint.encryptedAt(port);
      case ObbyEventIsupportToken(token: 'CASEMAPPING', :final value):
        saver.casemapping = value ?? '';
      case ObbyEventIsupportToken(token: 'CHANTYPES', :final value):
        saver.channelPrefixes = value ?? '';
      case ObbyEventKeysChanged():
        saver.areKeysKnown = true;
      case ObbyEventKeysRejected():
        saver.areKeysKnown = false;
      case ObbyEventModelChanged(:final change):
        _onChange(change);
      case ObbyEventHistoryPage():
        saver.addPage(event);
      case ObbyEventHistoryGap():
        saver.addGap(event);
      case ObbyEventSendConfirmed(:final id):
        saver.confirmSend(id);
      case ObbyEventSendFailed(:final id, :final reason):
        saver.failSend(id, reason);
      case ObbyEventCapabilitiesAcknowledged() ||
          ObbyEventRegistered() ||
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
          ObbyEventCommandTimedOut() ||
          ObbyEventAllowedCommandsChanged() ||
          ObbyEventBotsChanged() ||
          ObbyEventAuthToken() ||
          ObbyEventServicesChanged() ||
          ObbyEventPushRegistered() ||
          ObbyEventPushUnregistered() ||
          ObbyEventVoice() ||
          ObbyEventCallOfferNeeded() ||
          ObbyEventCallEnded() ||
          ObbyEventTypingChanged() ||
          ObbyEventPresenceChanged() ||
          ObbyEventServerReply() ||
          ObbyEventHistoryFailed() ||
          ObbyEventMaskListed() ||
          ObbyEventChannelListed() ||
          ObbyEventInviteLinks() ||
          ObbyEventNamedModesOffered() ||
          ObbyEventInvited() ||
          ObbyEventCommandRefused() ||
          ObbyEventLineRefused() ||
          ObbyEventEncryptionChanged() ||
          ObbyEventMessageWithheld() ||
          ObbyEventRawLine() ||
          ObbyEventTagMessage():
    }
  }

  void _onChange(ModelChange change) {
    switch (change) {
      case ModelChangeMessageAdded(:final target, :final message):
        saver.addMessage(target, message);
      case ModelChangeMessageEdited():
        saver.addEdit(change);
      case ModelChangeReadMarkerMoved(:final target, :final readMarker):
        saver.markRead(target, readMarker);
      case ModelChangeChannelRenamed(:final from, :final to) ||
          ModelChangeNickChanged(:final from, :final to):
        saver.renameChat(from, to);
      case ModelChangeChannelJoined() ||
          ModelChangeChannelParted() ||
          ModelChangeMemberChanged() ||
          ModelChangeMemberLeft() ||
          ModelChangeMembersReset() ||
          ModelChangePersonChanged() ||
          ModelChangeChannelTopicChanged() ||
          ModelChangeChannelModesChanged() ||
          ModelChangeMetadataChanged() ||
          ModelChangeWhoisReceived():
    }
  }
}
