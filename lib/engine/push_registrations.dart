import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/net/public_address.dart';
import 'package:obby_mobile/data/secrets/push_addresses.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:unifiedpush_platform_interface/data/failed_reason.dart';
import 'package:unifiedpush_platform_interface/data/push_endpoint.dart';
import 'package:unifiedpush_platform_interface/unifiedpush_platform_interface.dart';

/// A line that a server pushed to us.
typedef Pushed = ({String server, String line});

/// Lets each server tell us what we miss while the app is closed, through the
/// app that the reader chose to bring it.
///
/// Every server entry has an address of its own there. Whatever ends the right
/// to use it takes it back at once: from the server, by the account that gave
/// it, and from the app that made it.
final class PushRegistrations extends ChangeNotifier {
  new(this._sessions, this._values, this._secrets);

  /// Null where nothing can bring us a push, as on iOS.
  static UnifiedPushPlatform? get platform =>
      switch (UnifiedPushPlatform.instance) {
        DefaultUnifiedPush() => null,
        final platform => platform,
      };

  /// The platform says all it said before again to each new listener, so we
  /// listen once for as long as the process lives.
  static UnifiedPushPlatform? _heard;
  static PushRegistrations? _running;
  static void Function(Pushed pushed)? _onPushed;

  /// Gives [act] each push of this process, also those that came before.
  static Future<void> onPush(void Function(Pushed pushed) act) async {
    _onPushed = act;
    if (platform case final platform?) await _listenTo(platform);
  }

  static Future<void> _listenTo(UnifiedPushPlatform platform) async {
    if (identical(_heard, platform)) return;
    _heard = platform;
    await platform.initializeCallback(
      onNewEndpoint: (address, server) => _running?._onAddress(address, server),
      onRegistrationFailed: (reason, server) =>
          _running?._onFailure(reason, server),
      onUnregistered: (server) => _running?._onEnd(server),
      onMessage: (message, server) {
        // Only a server that has our key can have written the others.
        if (!message.decrypted) return;
        final line = utf8.decode(message.content, allowMalformed: true);
        _onPushed?.call((server: server, line: line));
      },
    );
  }

  final ValueListenable<List<Session>> _sessions;
  final ValueStore _values;
  final SecretStore _secrets;
  final List<_Registration> _all = [];
  AppLifecycleListener? _lifecycle;
  bool _isAllowed = false;

  late final ValueListenable<String> _carrier = _values.of(Setting.pushCarrier);
  late final ValueListenable<bool> _isOn = _values.of(
    Setting.showNotifications,
  );

  /// Whether the app that brings the push waits for the reader.
  bool get needsReader => _all.any((it) => it.needsReader);

  /// The servers that push nothing to us, as far as we know.
  List<String> get silentServers => [
    for (final it in _all)
      if (_isWanted(it) && it.isSilent) it.server,
  ];

  Future<void> start() async {
    final platform = PushRegistrations.platform;
    if (_running == this || platform == null) return;
    _running = this;
    await _listenTo(platform);
    final carrier = await platform.getDistributor();
    _isAllowed = await areNotificationsAllowed();
    if (_running != this) return;
    _carrier.addListener(_onCarrier);
    _isOn.addListener(_askSystem);
    _sessions.addListener(_follow);
    _lifecycle = AppLifecycleListener(onResume: _askSystem);
    _follow();
    if (carrier != null && carrier != _carrier.value) _onCarrier();
  }

  /// Takes in what came for the servers that still push to us, and ends when it
  /// is saved. It needs no connection.
  Future<void> read(List<Pushed> all) async {
    final sessions = <Session>{};
    for (final (:server, :line) in all.sortedBy((it) => _timeOf(it.line))) {
      final session = _sessions.value.firstWhereOrNull(
        (session) => session.server == server,
      );
      if (session == null || !await _isExpected(session)) continue;
      session.send(CommandReadPushed(line: line));
      sessions.add(session);
    }
    await sessions.map((session) => session.finishSaving()).wait;
  }

  static final _time = RegExp('^@(?:[^ ]*;)?time=([^; ]+)');

  /// What says how far we read has no time, and counts for all that we have.
  static String _timeOf(String line) => _time.firstMatch(line)?[1] ?? '~';

  /// A push can be on its way while the reader turns it off or logs in as
  /// somebody else.
  Future<bool> _isExpected(Session session) async {
    final Session(:server) = session;
    final given = PushAddresses(server, _secrets);
    return await given.load() &&
        _isOn.value &&
        hasCarrier(_carrier.value) &&
        _values.of(Setting.isEnabled, server: server).value &&
        given.all.any(
          (it) =>
              it.host == networkOf(_values, server).address &&
              it.login == session.account,
        );
  }

  Future<void> _askSystem() async {
    final isAllowed = await areNotificationsAllowed();
    if (_running != this) return;
    _isAllowed = isAllowed;
    _all.forEach(_check);
  }

  /// A server that is not connected still has an address at the app before,
  /// which only hears of that until we save another one.
  void _onCarrier() => _all
    ..forEach(_drop)
    ..forEach(_check);

  void _follow() {
    final sessions = _sessions.value;
    _all.removeWhere((it) {
      final isGone = !sessions.contains(it.session);
      if (isGone) {
        _leave(it);
        _drop(it);
        it.stop();
      }
      return isGone;
    });
    for (final session in sessions) {
      if (_all.any((it) => it.session == session)) continue;
      final it = _Registration(
        session,
        _values,
        _secrets,
        onChange: _check,
        onLeaving: _leave,
        onAnswer: notifyListeners,
      );
      _all.add(it);
      unawaited(_check(it));
    }
  }

  static bool hasCarrier(String carrier) =>
      carrier.isNotEmpty && carrier != noCarrier;

  /// What the reader chose when nobody shall bring a push.
  static const noCarrier = 'none';

  bool _isWanted(_Registration it) =>
      _isOn.value &&
      _isAllowed &&
      it.isEnabled.value &&
      hasCarrier(_carrier.value);

  /// Brings the server, and the app that makes the addresses, to what the
  /// reader wants now.
  Future<void> _check(_Registration it) async {
    final session = it.session;
    if (!_isWanted(it)) _drop(it);
    final stay = session.departures.value;
    if (!await it.given.load()) return;
    final state = await session.readState();
    if (stay != session.departures.value || !_all.contains(it)) return;
    if (state == null || state.phase != .registered) return;
    final ClientState(me: LocalUser(:account), services: Services(:pushKey)) =
        state;
    it.hasNoWay = _isWanted(it) && (account == null || pushKey == null);
    // The key can come a moment after the login.
    if (it.hasNoWay && account != null) return notifyListeners();
    final host = networkOf(_values, it.server).address;
    final asked = _isWanted(it) && account != null
        ? (host: host, account: account, login: session.account, key: pushKey!)
        : null;
    if (asked == null || it.asked != null && it.asked != asked) {
      _drop(it);
    }
    // After a start, the app can give us the address of the last run again.
    if (account != null && (it.isDropped || it.address != null)) {
      _takeBackOld(it, host, account);
    }
    if (asked != null && it.asked == null) {
      it
        ..asked = asked
        ..isRenewed = false;
      _register(it);
    }
    notifyListeners();
    await _give(it);
  }

  void _register(_Registration it) {
    it.isDropped = false;
    // The plugin forgets this with the last address.
    unawaited(platform!.saveDistributor(_carrier.value));
    unawaited(platform!.register(it.server, const [], null, it.asked!.key));
  }

  /// The server hears of it with [_takeBackOld], once we know who we are there.
  void _drop(_Registration it) {
    if (it.isDropped && it.asked == null) return;
    unawaited(platform!.unregister(it.server));
    it
      ..asked = null
      ..address = null
      ..isTold = false
      ..needsReader = it.isRefused = it.hasNoWay = false
      ..isDropped = true;
    notifyListeners();
  }

  /// The connection still stands, but only for this moment.
  void _leave(_Registration it) {
    final _Registration(:asked, :address) = it;
    if (asked == null) return;
    final now = it.session.state.value;
    if (address != null &&
        it.isTold &&
        now.phase == .registered &&
        now.me.account == asked.account) {
      it.takeBack(asked.at(address));
    }
    _drop(it);
  }

  /// All that this account ever gave the server, except the address of now.
  void _takeBackOld(_Registration it, String host, String account) {
    for (final old in it.given.all) {
      if (old.host == host &&
          old.account == account &&
          old.url != it.address?.url) {
        it.takeBack(old);
      }
    }
  }

  /// Gives the server the address, once for each connection, since a server can
  /// forget one that it has not heard for long.
  Future<void> _give(_Registration it) async {
    final _Registration(:asked, :address) = it;
    final keys = address?.pubKeySet;
    if (asked == null || address == null || keys == null || it.isTold) return;
    final given = asked.at(address);
    final isOfOther = it.given.all.any(
      (old) => old.url == given.url && old != given,
    );
    if (isOfOther && !it.isRenewed) {
      it
        ..isRenewed = true
        ..address = null;
      unawaited(platform!.unregister(it.server));
      return _register(it);
    }
    if (isOfOther || !_isSafe(address.url)) {
      it
        ..address = null
        ..isRefused = true;
      return notifyListeners();
    }
    it.isTold = true;
    final isSaved = await it.given.add(given);
    if (!it.isTold || it.address != address) return;
    it.isTold = isSaved;
    if (!isSaved) return;
    it.takenBack.remove(given);
    it.session.send(
      CommandRegisterPush(
        endpoint: address.url,
        p256dh: keys.pubKey,
        auth: keys.auth,
      ),
    );
  }

  /// Another app gave us this address, and the server sends to it. A name can
  /// be of a push service at home, which only the server has to reach.
  static bool _isSafe(String address) {
    final uri = Uri.tryParse(address);
    if (uri == null || !uri.isScheme('https') || uri.userInfo.isNotEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    final number = InternetAddress.tryParse(host);
    return host.isNotEmpty &&
        host != 'localhost' &&
        !host.endsWith('.localhost') &&
        (number == null || isPublicAddress(number));
  }

  _Registration? _askedFor(String server) =>
      _all.firstWhereOrNull((it) => it.server == server && it.asked != null);

  void _onAddress(PushEndpoint address, String server) {
    final it = _askedFor(server);
    if (it == null) return;
    if (it.address?.url != address.url) it.isTold = false;
    it
      ..address = address
      ..needsReader = it.isRefused = false;
    unawaited(_check(it));
  }

  void _onFailure(FailedReason reason, String server) {
    _askedFor(server)
      ?..needsReader = reason == .actionRequired
      ..isRefused = true;
    notifyListeners();
  }

  void _onEnd(String server) {
    final it = _askedFor(server);
    // This can be about the address before, which we took back.
    if (it == null || it.address == null) return;
    it
      ..address = null
      ..isTold = false
      ..isRefused = it.isDropped = true;
    notifyListeners();
    unawaited(_check(it));
  }

  @override
  void dispose() {
    if (_running == this) _running = null;
    _lifecycle?.dispose();
    _carrier.removeListener(_onCarrier);
    _isOn.removeListener(_askSystem);
    _sessions.removeListener(_follow);
    for (final it in _all) {
      it.stop();
    }
    super.dispose();
  }
}

typedef _Asked = ({String host, String account, String login, String key});

extension on _Asked {
  PushAddress at(PushEndpoint address) =>
      (host: host, account: account, login: login, url: address.url);
}

/// How far one server is.
final class _Registration {
  new(
    this.session,
    ValueStore values,
    SecretStore secrets, {
    required this._onChange,
    required this._onLeaving,
    required this._onAnswer,
  }) : isEnabled = values.of(Setting.isEnabled, server: session.server),
       given = PushAddresses(session.server, secrets) {
    session.departures.addListener(_leave);
    isEnabled.addListener(_change);
    session.state.addListener(_onAnswer);
    _events = session.events.listen((events) => events.forEach(_onEvent));
  }

  final Session session;
  final ValueListenable<bool> isEnabled;
  final PushAddresses given;
  final void Function(_Registration it) _onChange;
  final void Function(_Registration it) _onLeaving;
  final VoidCallback _onAnswer;
  late final StreamSubscription<void> _events;

  String get server => session.server;

  /// What we asked an address for. Without an address we ask again with the
  /// next connection.
  _Asked? asked;
  PushEndpoint? address;

  /// Whether we asked once more, since somebody else had the address.
  bool isRenewed = false;

  /// Whether the server got the address over this connection.
  bool isTold = false;

  /// What the server shall forget, since we connected.
  final Set<PushAddress> takenBack = {};

  /// We are a guest there, or the server has no push.
  bool hasNoWay = false;

  /// The server, or the app that makes the addresses, said no.
  bool isRefused = false;
  bool needsReader = false;

  bool get isSilent =>
      hasNoWay ||
      isRefused ||
      session.state.value.phase == .disconnected && given.all.isEmpty;

  /// Whether the app that makes the addresses has none for us. We do not know
  /// that at the start, since an earlier run can have left one.
  bool isDropped = false;

  void takeBack(PushAddress old) {
    if (!takenBack.add(old)) return;
    session.send(CommandUnregisterPush(endpoint: old.url));
  }

  void _change() => _onChange(this);
  void _leave() => _onLeaving(this);

  void _onEvent(ObbyEvent event) {
    switch (event) {
      case ObbyEventRegistered():
        isTold = false;
        takenBack.clear();
        if (address == null) asked = null;
        _change();
      case ObbyEventLoggedIn() ||
          ObbyEventLoggedOut() ||
          ObbyEventServicesChanged() ||
          ObbyEventEventsLost():
        _change();
      case ObbyEventPushRegistered(:final endpoint)
          when endpoint == address?.url:
        isRefused = false;
        _onAnswer();
      case ObbyEventPushUnregistered(:final endpoint):
        for (final old in takenBack) {
          if (old.url == endpoint) unawaited(given.remove(old));
        }
      case ObbyEventServerReply(
            severity: .fail,
            command: 'WEBPUSH',
            :final context,
          )
          when context.contains('REGISTER'):
      case ObbyEventCommandRefused(command: 'register_push'):
        isRefused = true;
        _onAnswer();
      case _:
    }
  }

  void stop() {
    given.close();
    session.departures.removeListener(_leave);
    isEnabled.removeListener(_change);
    session.state.removeListener(_onAnswer);
    unawaited(_events.cancel());
  }
}
