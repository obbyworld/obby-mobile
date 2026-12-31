import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/session.dart';

import '../../test/engine/engine_fixture.dart';
import '../live_connections/raw_client.dart';
import 'browser.dart';

final int _port = int.parse(Platform.environment['IRC_PORT'] ?? '16667');

/// More than the packets that a mixed up header extension lets through.
const _longEnough = Duration(seconds: 8);

/// Calls at the test server of `make server`, with the WebRTC of a browser:
///
///     LAN_IP=<the address of this machine> make server
///     flutter test tool/live_calls/live_calls.dart
void main() {
  setUpAll(LiveBinding.new);
  setUp(Browser.start);

  test('two people hear and see each other, only through the relay', () async {
    final channel = _newChannel();
    final ada = await _Caller.enter('ada', channel);
    final bob = await _Caller.enter('bob', channel);
    await ada.join();
    await bob.join();
    ada.call.picture.wish = .camera;
    await bob.call.pictures.until((it) => it.isNotEmpty);
    await Future<void>.delayed(_longEnough);
    expect(await ada.newBytes('inbound-rtp', 'audio'), [isPositive]);
    expect(await bob.newBytes('inbound-rtp', 'audio'), [isPositive]);
    expect(await bob.newBytes('inbound-rtp', 'video'), [isPositive]);
    for (final candidate in [
      ...await ada.reports('local-candidate'),
      ...await bob.reports('local-candidate'),
    ]) {
      expect(candidate.values['candidateType'], 'relay');
    }

    ada.call.sound.wish = null;
    await ada.call.sound.now.until((it) => it.state == .off);
    // One last packet may already be on its way.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await ada.newBytes('outbound-rtp', 'audio'), [0]);
    ada.call.picture.wish = null;
    await ada.call.picture.now.until((it) => it.state == .off);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await ada.newBytes('outbound-rtp', 'video'), [0]);
  });

  test('everyone hears everyone when they all join at once', () async {
    final channel = _newChannel();
    final people = [
      for (var i = 0; i < 8; i++) await _Caller.enter('p$i', channel),
    ];
    await people.map((it) => it.join()).wait;
    await Future<void>.delayed(const Duration(seconds: 20));
    for (final person in people) {
      final heard = await person.newBytes('inbound-rtp', 'audio');
      expect(heard.where((it) => it > 0), hasLength(people.length - 1));
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a call comes back after the network was away', () async {
    final channel = _newChannel();
    final cable = await Cable.to(_port);
    addTearDown(cable.remove);
    final ada = await _Caller.enter('ada', channel, port: cable.port);
    final bob = await _Caller.enter('bob', channel);
    await ada.join();
    await bob.join();
    ada.call.sound.wish = null;
    ada.call.picture.wish = .camera;
    await bob.call.pictures.until((it) => it.isNotEmpty);
    cable.cut();
    await ada.call.phase.until((it) => it is CallReturning);
    await ada.call.phase.until((it) => it is CallRunning);
    await ada.call.picture.now.until((it) => it.state == .on);
    expect(ada.call.sound.now.value.state.name, 'off');
    await Future<void>.delayed(_longEnough);
    expect(await ada.newBytes('inbound-rtp', 'audio'), contains(isPositive));
    expect(await bob.newBytes('inbound-rtp', 'video'), contains(isPositive));
  });

  test('a guest keeps the call when their old nick is free again', () async {
    final channel = _newChannel();
    final cable = await Cable.to(_port);
    addTearDown(cable.remove);
    final ada = await _Caller.enter('ada', channel, port: cable.port);
    final bob = await _Caller.enter('bob', channel);
    await ada.join();
    await bob.join();
    final nick = ada.nick;
    final endOldConnection = cable.lose();
    await ada.call.phase.until((it) => it is CallReturning);
    await ada.call.phase.until((it) => it is CallRunning);
    expect(ada.nick, isNot(nick));

    endOldConnection();
    await ada.call.phase.until((it) => it is CallReturning);
    await ada._session.state.until((it) => it.me.nick == nick);
    await ada.call.phase.until((it) => it is CallRunning);
    await ada.call.sound.now.until((it) => it.state == .on);
    await Future<void>.delayed(_longEnough);
    expect(ada.call.phase.value, isA<CallRunning>());
    expect(await ada.newBytes('inbound-rtp', 'audio'), contains(isPositive));
    expect(await bob.newBytes('inbound-rtp', 'audio'), contains(isPositive));
    expect(bob.participants, unorderedEquals([nick, bob.nick]));
  }, timeout: const Timeout(Duration(minutes: 2)));
}

String _newChannel() => '^call${DateTime.now().millisecondsSinceEpoch}';

final class _Caller {
  new _(this._session, this._channel, ValueStore values)
    : _calls = Calls(values);

  static Future<_Caller> enter(String name, String channel, {int? port}) async {
    final nick = '$name${DateTime.now().millisecondsSinceEpoch % 100000}';
    final phone = await Phone.start()
      ..addServer('one', port: port ?? _port, nick: nick, channels: [channel]);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.targets.until((it) => it.any((chat) => chat.isChannel));
    final caller = _Caller._(session, channel, phone.values);
    addTearDown(caller._calls.leave);
    return caller;
  }

  final Session _session;
  final String _channel;
  final Calls _calls;

  Call get call => _calls.current.value!;
  String get nick => _session.state.value.me.nick;
  Iterable<String> get participants =>
      _session.state.value.call!.participants.values.map((it) => it.nick);

  Future<void> join() async {
    _calls.join(_session, _channel);
    call.phase.addListener(call.consent);
    await call.sound.now.until((it) => it.state == .on);
  }

  Future<Iterable<StatsReport>> reports(String type) async =>
      (await call.sound.link!.statistics()).where((it) => it.type == type);

  /// What arrives or leaves within a second, for each sound or picture.
  Future<List<num>> newBytes(String type, String kind) async {
    Future<Map<String, num>> count() async => {
      for (final StatsReport(:id, :values) in await reports(type))
        if (values['kind'] == kind)
          id: (values['bytesReceived'] ?? values['bytesSent'] ?? 0) as num,
    };
    final before = await count();
    await Future<void>.delayed(const Duration(seconds: 1));
    return [
      for (final MapEntry(:key, :value) in (await count()).entries)
        value - (before[key] ?? 0),
    ];
  }
}
