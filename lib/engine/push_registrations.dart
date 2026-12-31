import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:unifiedpush_platform_interface/data/failed_reason.dart';
import 'package:unifiedpush_platform_interface/data/push_endpoint.dart';
import 'package:unifiedpush_platform_interface/unifiedpush_platform_interface.dart';

/// Lets each server tell us what we miss while the app is closed, through the
/// app that the reader chose to bring it.
///
/// Every server entry has an address of its own there, which goes with the
/// entry, with its account and with the switch for notifications.
final class PushRegistrations extends ChangeNotifier {
  new(this._sessions, this._values, this._gate);

  /// Null where nothing can bring us a push, as on iOS.
  static UnifiedPushPlatform? get platform =>
      switch (UnifiedPushPlatform.instance) {
        DefaultUnifiedPush() => null,
        final platform => platform,
      };

  final ValueListenable<List<Session>> _sessions;
  final ValueStore _values;
  final Gate _gate;
  final Map<Session, _Registration> _all = {};
  bool _isRunning = false;

  late final ValueListenable<String> _carrier = _values.of(Setting.pushCarrier);
  late final ValueListenable<bool> _isOn = _values.of(
    Setting.showNotifications,
  );

  /// Whether the app that brings the push waits for the reader.
  bool get needsReader => _all.values.any((it) => it.needsReader);

  /// The connected servers that push nothing to us.
  List<String> get silentServers => [
    for (final MapEntry(key: session, value: it) in _all.entries)
      if (session.state.value.phase == .registered && !it.isConfirmed)
        session.server,
  ];

  Future<void> start() async {
    final platform = PushRegistrations.platform;
    if (_isRunning || platform == null) return;
    _isRunning = true;
    await platform.initializeCallback(
      onNewEndpoint: _onAddress,
      onRegistrationFailed: _onFailure,
      onUnregistered: _onEnd,
    );
    if (!_isRunning) return;
    _carrier.addListener(_checkAll);
    _isOn.addListener(_checkAll);
    _sessions.addListener(_follow);
    _follow();
  }

  void _follow() {
    final sessions = _sessions.value;
    for (final session in [..._all.keys]) {
      if (sessions.contains(session)) continue;
      final it = _all.remove(session)!..stop();
      _drop(session, it);
    }
    for (final session in sessions) {
      _all[session] ??= _Registration(
        session,
        _values,
        onChange: () => _check(session),
        onAccount: () => _drop(session, _all[session]!),
        onConfirmed: notifyListeners,
      );
    }
    _checkAll();
  }

  void _checkAll() => _all.keys.forEach(_check);

  void _check(Session session) {
    final it = _all[session]!;
    final isEnabled = _values.of(Setting.isEnabled, server: session.server);
    final carrier = _carrier.value;
    if (!_isOn.value || !isEnabled.value || !hasCarrier(carrier)) {
      return _drop(session, it);
    }
    final ClientState(:phase, :me, :services) = session.state.value;
    if (phase != .registered) {
      it.isTold = it.isConfirmed = false;
      if (it.address == null) it.asked = null;
      return notifyListeners();
    }
    final (account, key) = (me.account, services.pushKey);
    if (account == null) return _drop(session, it);
    if (key == null) return;
    final asked = (carrier: carrier, account: account, key: key);
    if (it.asked == asked) return unawaited(_tell(session, it));
    if (it.asked != null) _drop(session, it);
    it
      ..asked = asked
      ..isDropped = false;
    unawaited(platform!.saveDistributor(carrier));
    unawaited(platform!.register(session.server, const [], null, key));
  }

  static bool hasCarrier(String carrier) =>
      carrier.isNotEmpty && carrier != noCarrier;

  /// What the reader chose when nobody shall bring a push.
  static const noCarrier = 'none';

  /// The server forgets an address that we cannot take back ourselves, once the
  /// app that made it refuses the next push.
  void _drop(Session session, _Registration it) {
    if (it.isDropped) return;
    _takeBack(session, it);
    unawaited(platform!.unregister(session.server));
    it
      ..asked = null
      ..needsReader = false
      ..isDropped = true;
    notifyListeners();
  }

  void _takeBack(Session session, _Registration it) {
    if (it.address case final address? when it.isTold) {
      session.send(CommandUnregisterPush(endpoint: address.url));
    }
    it
      ..address = null
      ..isTold = it.isConfirmed = false;
  }

  /// Gives the server the address, once for each connection, since a server can
  /// forget one that it has not heard for long.
  Future<void> _tell(Session session, _Registration it) async {
    final address = it.address;
    final keys = address?.pubKeySet;
    if (address == null || keys == null || it.isTold) return;
    it.isTold = true;
    final isSafe = await _isSafe(address.url);
    if (!it.isTold || it.address != address) return;
    if (!isSafe) {
      it
        ..address = null
        ..isTold = false;
      return;
    }
    session.send(
      CommandRegisterPush(
        endpoint: address.url,
        p256dh: keys.pubKey,
        auth: keys.auth,
      ),
    );
  }

  /// Another app gave us this address, and the server sends to it.
  Future<bool> _isSafe(String address) async {
    final uri = Uri.tryParse(address);
    return uri != null &&
        uri.isScheme('https') &&
        uri.userInfo.isEmpty &&
        await _gate.network.isPublic(uri.host);
  }

  (Session, _Registration)? _askedFor(String server) {
    for (final MapEntry(key: session, value: it) in _all.entries) {
      if (session.server == server && it.asked != null) return (session, it);
    }
    return null;
  }

  void _onAddress(PushEndpoint address, String server) {
    if (_askedFor(server) case (final session, final it)?) {
      if (it.address?.url != address.url) _takeBack(session, it);
      it
        ..address = address
        ..needsReader = false;
      _check(session);
      notifyListeners();
    }
  }

  void _onFailure(FailedReason reason, String server) {
    if (_askedFor(server) case (_, final it)?) {
      it.needsReader = switch (reason) {
        .actionRequired => true,
        .network || .internalError || .vapidRequired => false,
      };
      notifyListeners();
    }
  }

  void _onEnd(String server) {
    if (_askedFor(server) case (final session, final it)?) {
      _takeBack(session, it);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isRunning = false;
    _carrier.removeListener(_checkAll);
    _isOn.removeListener(_checkAll);
    _sessions.removeListener(_follow);
    for (final it in _all.values) {
      it.stop();
    }
    super.dispose();
  }
}

/// How far one server is.
final class _Registration {
  new(
    this._session,
    ValueStore values, {
    required this._onChange,
    required this._onAccount,
    required this._onConfirmed,
  }) : _account = values.of(Setting.account, server: _session.server),
       _isEnabled = values.of(Setting.isEnabled, server: _session.server) {
    _session.state.addListener(_onChange);
    _isEnabled.addListener(_onChange);
    _account.addListener(_onAccount);
    _events = _session.events.listen((events) {
      for (final ObbyEventPushRegistered(:endpoint)
          in events.whereType<ObbyEventPushRegistered>()) {
        if (endpoint != address?.url) continue;
        isConfirmed = true;
        _onConfirmed();
      }
    });
  }

  final Session _session;
  final ValueListenable<String> _account;
  final ValueListenable<bool> _isEnabled;
  final VoidCallback _onChange;
  final VoidCallback _onAccount;
  final VoidCallback _onConfirmed;
  late final StreamSubscription<void> _events;

  /// What we asked an address for. Without an address we ask again with the
  /// next connection.
  ({String carrier, String account, String key})? asked;
  PushEndpoint? address;

  /// Whether the server got the address over this connection.
  bool isTold = false;
  bool isConfirmed = false;
  bool needsReader = false;

  /// An earlier run can have left something.
  bool isDropped = false;

  void stop() {
    _session.state.removeListener(_onChange);
    _isEnabled.removeListener(_onChange);
    _account.removeListener(_onAccount);
    unawaited(_events.cancel());
  }
}
