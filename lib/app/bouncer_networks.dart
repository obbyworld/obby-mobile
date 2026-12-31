import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/features/servers/bouncer/network_list.dart';

/// The networks that a bouncer connects to for the reader, by its own ids.
///
/// Each one we use is a server of its own on the rail, with a connection of its
/// own. One that the bouncer is connected to comes on the rail by itself.
final class BouncerNetworks {
  new(this._session, this._values, this._connections) {
    // A network has the same capability, and is not a bouncer for others.
    if (_values.of(Setting.bouncer, server: _session.server).value.isNotEmpty) {
      return;
    }
    _events = _session.events.listen((events) => events.forEach(_onEvent));
    _session.state.addListener(_ask);
    _lastAccount = _account.value;
    _account.addListener(_onAccount);
  }

  static const capability = 'soju.im/bouncer-networks';

  final Session _session;
  final ValueStore _values;
  final Connections _connections;
  StreamSubscription<void>? _events;
  late final ValueNotifier<String> _account = _values.of(
    Setting.account,
    server: _session.server,
  );
  late String _lastAccount;
  bool _isNewConnection = false;

  /// A server we should not trust that far cannot fill the rail by itself.
  static const _mostByThemselves = 50;

  bool get isBouncer =>
      _events != null &&
      (all.isNotEmpty || capabilityOf(_session, capability) != null);

  List<BouncerNetwork> get all => _session.state.value.bouncerNetworks;

  Iterable<Session> get _sessions => networksOf(
    _values,
    _session.server,
  ).map((server) => _connections[server]).nonNulls;

  /// The server on the rail for the network [id], or null before we use it.
  String? serverOf(String id) => networksOf(
    _values,
    _session.server,
  ).where((server) => _idOf(server) == id).firstOrNull;

  String _idOf(String server) =>
      _values.of(Setting.bouncerNetwork, server: server).value;

  /// Connects to a network, and gives back its server on the rail.
  String open(BouncerNetwork network) {
    if (serverOf(network.id) case final server?) {
      if (!_values.of(Setting.isEnabled, server: server).value) {
        _connections[server]?.connect();
      }
      return server;
    }
    final server = '${Session.newId()}';
    ValueNotifier<T> of<T extends Object>(Setting<T> setting) =>
        _values.of(setting, server: server);
    of(Setting.bouncer).value = _session.server;
    of(Setting.bouncerNetwork).value = network.id;
    of(Setting.serverName).value = nameOfNetwork(network);
    of(Setting.nick).value =
        network.attributes['nickname'] ??
        _values.of(Setting.nick, server: _session.server).value;
    final servers = _values.of(Setting.servers);
    servers.value = [...servers.value, server];
    _connections.add(server);
    return server;
  }

  void _onEvent(ObbyEvent event) {
    if (event is ObbyEventRegistered) {
      _isNewConnection = true;
      unawaited(_session.savedSecrets.then((_) => _connectRefused()));
    } else if (event case ObbyEventBouncerNetworkChanged(:final network)) {
      if (serverOf(network.id) case final server?) {
        _values.of(Setting.serverName, server: server).value = nameOfNetwork(
          network,
        );
      } else if (network.attributes['state'] == 'connected' &&
          _sessions.length < _mostByThemselves) {
        open(network);
      }
    } else if (event case ObbyEventBouncerNetworkRemoved(:final id)) {
      // Its saved chats stay until the reader removes it.
      _connections[serverOf(id) ?? '']?.disconnect();
    }
  }

  /// A bouncer that does not announce its networks has to be asked.
  void _ask() {
    if (!_isNewConnection || capabilityOf(_session, capability) == null) return;
    _isNewConnection = false;
    if (capabilityOf(_session, '$capability-notify') != null) return;
    _session.send(const CommandManageBouncer(request: BouncerRequestList()));
  }

  /// What kept the bouncer from letting us in is solved now.
  void _connectRefused() {
    for (final session in _sessions) {
      switch (session.problem.value) {
        case UntrustedCertificate() ||
            BadAddress() ||
            PasswordMissing() ||
            LoginFailed():
          session.connect();
        case Unreachable() || LoginStepNeeded() || NetworkGone() || null:
      }
    }
  }

  /// The session of the bouncer saves the password right after the account. The
  /// chats of every network go where those of the bouncer go.
  void _onAccount() {
    final login = _lastAccount;
    _lastAccount = _account.value;
    final takesHistory = _session.takesHistory;
    unawaited(
      Future(() async {
        await _session.savedSecrets;
        for (final session in _sessions) {
          final (:address, login: _, :bouncerNetwork) = networkOf(
            _values,
            session.server,
          );
          session.useSettings(
            historyFrom: takesHistory
                ? (
                    address: address,
                    login: login,
                    bouncerNetwork: bouncerNetwork,
                  )
                : null,
          );
        }
      }),
    );
  }

  void dispose() {
    unawaited(_events?.cancel());
    _session.state.removeListener(_ask);
    _account.removeListener(_onAccount);
  }
}
