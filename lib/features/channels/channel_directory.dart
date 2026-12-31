import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/engine/session.dart';

/// What a server can narrow its list down to, by the letter of its `ELIST`.
enum ChannelFilter {
  minUsers('U'),
  maxUsers('U'),
  createdAfter('C'),
  createdBefore('C'),
  topicAfter('T'),
  topicBefore('T'),
  mask('M'),
  notMask('N');

  new(this._letter);

  final String _letter;

  static List<ChannelFilter> offeredBy(ClientState state) {
    final letters = state.isupport['ELIST']?.toUpperCase() ?? '';
    return [
      for (final filter in values)
        if (letters.contains(filter._letter)) filter,
    ];
  }

  bool get isMask => switch (this) {
    mask || notMask => true,
    minUsers ||
    maxUsers ||
    createdAfter ||
    createdBefore ||
    topicAfter ||
    topicBefore => false,
  };

  /// The server compares strictly, and counts a time in minutes back from now.
  String _wordFor(String value) => switch (this) {
    minUsers => '>${int.parse(value) - 1}',
    maxUsers => '<${int.parse(value) + 1}',
    createdAfter => 'C<$value',
    createdBefore => 'C>$value',
    topicAfter => 'T<$value',
    topicBefore => 'T>$value',
    mask => value,
    notMask => '!$value',
  };
}

/// The channels a server lists. A large network sends thousands of them, so we
/// ask once and keep the answer.
final class ChannelDirectory extends ChangeNotifier {
  new(this._session, {this._patience = const Duration(minutes: 2)}) {
    _events = _session.events.expand((events) => events).listen(_onEvent);
    _session.state.addListener(_onState);
  }

  final Session _session;
  final Duration _patience;
  late final StreamSubscription<void> _events;
  Timer? _waiting;

  /// How many lists we asked for that can still come, also after we gave up.
  int _asked = 0;
  NetworkKey? _network;

  /// Null until they are here. Another address or account sees others.
  List<ListedChannel>? get channels =>
      _network == _session.keyOf('').network ? _channels : null;
  List<ListedChannel>? _channels;

  bool get isLoading => _waiting != null;

  bool get hasFailed => _hasFailed;
  bool _hasFailed = false;

  /// What came back when it failed, if anything.
  ObbyEvent? get failure => _failure;
  ObbyEvent? _failure;

  /// What the reader typed for each filter.
  Map<ChannelFilter, String> get filters => _filters;
  Map<ChannelFilter, String> _filters = const {};

  /// Whether a page shows what comes of it.
  bool get isShown => hasListeners;

  /// Called for a list that the reader asked for with a typed command.
  VoidCallback? onTyped;

  void load({Map<ChannelFilter, String>? filters}) {
    if (_session.state.value.phase != ConnectionPhase.registered) return;
    final offered = ChannelFilter.offeredBy(_session.state.value);
    _filters = filters ?? _filters;
    _session.send(
      CommandListChannels(
        filters: [
          for (final MapEntry(key: filter, :value) in _filters.entries)
            if (offered.contains(filter)) filter._wordFor(value),
        ],
      ),
    );
    _asked++;
    _waiting?.cancel();
    _waiting = Timer(_patience, _fail);
    _hasFailed = false;
    notifyListeners();
  }

  void _onEvent(ObbyEvent event) {
    if (event case ObbyEventChannelsListed(:final channels)) {
      final isTyped = _asked == 0;
      if (!isTyped) _asked--;
      _stopWaiting();
      _network = _session.keyOf('').network;
      _channels = channels.sortedBy<num>((channel) => -channel.users);
      _hasFailed = false;
      notifyListeners();
      if (isTyped) onTyped?.call();
    } else if (event is ObbyEventChannelListFailed && _asked > 0) {
      _asked--;
      _fail(event);
    }
  }

  void _onState() {
    if (_session.state.value.phase == ConnectionPhase.registered) return;
    _asked = 0;
    if (isLoading) {
      _stopWaiting();
      notifyListeners();
    }
  }

  void _fail([ObbyEvent? failure]) {
    _stopWaiting();
    _hasFailed = true;
    _failure = failure;
    notifyListeners();
  }

  void _stopWaiting() {
    _waiting?.cancel();
    _waiting = null;
  }

  @override
  void dispose() {
    _waiting?.cancel();
    unawaited(_events.cancel());
    _session.state.removeListener(_onState);
    super.dispose();
  }
}
