import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/push_registrations.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:unifiedpush_platform_interface/data/failed_reason.dart';

import 'connected_session.dart';
import 'fake_push.dart';

const _address = 'https://push.example.org/abc';

final class _Stage {
  late final FakePush push;
  late final ValueStore values;
  late final PushRegistrations registrations;
  late final ValueNotifier<List<Session>> sessions;
  final List<String> told = [];

  static Future<_Stage> open(
    WidgetTester tester, {
    String? account = 'maya',
  }) async {
    final stage = _Stage()..push = FakePush.install();
    final (phone, session) = await connectedSession(
      tester,
      account: account,
      services: const Services(
        openFileHosts: [],
        tokenServices: {},
        pushKey: 'key',
      ),
      onSend: (command) {
        switch (command) {
          case CommandRegisterPush(:final endpoint, :final p256dh, :final auth):
            stage.told.add('+$endpoint $p256dh $auth');
            return [ObbyEventPushRegistered(endpoint: endpoint)];
          case CommandUnregisterPush(:final endpoint):
            stage.told.add('-$endpoint');
          case _:
        }
        return const [];
      },
    );
    stage
      ..values = phone.values
      ..sessions = ValueNotifier([session])
      ..registrations = PushRegistrations(
        stage.sessions,
        phone.values,
        Gate(
          cacheDirectory: Directory('${phone.folder.path}/push'),
          network: GateNetwork(
            lookup: (host) async => [
              InternetAddress(switch (host) {
                'push.example.org' => '93.184.215.14',
                'router.example.org' => '192.168.0.1',
                _ => host,
              }),
            ],
          ),
        ),
      );
    addTearDown(() => stage.registrations.dispose());
    await stage.registrations.start();
    return stage;
  }

  void turnOn() {
    values.of(Setting.pushCarrier).value = 'org.example.push';
    values.of(Setting.showNotifications).value = true;
  }

  Future<void> give(WidgetTester tester, String address) async {
    push.give(address, 'one');
    await pumpEventQueue();
    await tester.pump();
  }
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the server gets an address only while the reader wants it', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    stage.values.of(Setting.showNotifications).value = true;
    expect(stage.push.registered, isEmpty);

    stage.turnOn();
    expect(stage.push.registered, {'one': 'key'});
    expect(stage.push.carrier, 'org.example.push');
    expect(stage.registrations.silentServers, ['one']);
    await stage.give(tester, _address);
    expect(stage.told, ['+$_address public secret']);
    expect(stage.registrations.silentServers, isEmpty);

    // The app there can move us to another address.
    await stage.give(tester, '$_address/2');
    expect(stage.told.skip(1), ['-$_address', '+$_address/2 public secret']);

    stage.told.clear();
    stage.values.of(Setting.showNotifications).value = false;
    expect(stage.push.registered, isEmpty);
    await pumpEventQueue();
    expect(stage.told, ['-$_address/2']);

    // An address that comes too late.
    await stage.give(tester, _address);
    expect(stage.told, hasLength(1));
  });

  for (final (name, address) in [
    ('without encryption', 'http://push.example.org/abc'),
    ('in the own network', 'https://router.example.org/abc'),
    ('of this device', 'https://127.0.0.1/abc'),
    ('with a login', 'https://me@push.example.org/abc'),
  ]) {
    testWidgets('an address $name goes to no server', (tester) async {
      final stage = await _Stage.open(tester);
      stage.turnOn();
      await stage.give(tester, address);
      expect(stage.registrations.silentServers, ['one']);
      stage.values.of(Setting.showNotifications).value = false;
      await pumpEventQueue();
      expect(stage.told, isEmpty);
    });
  }

  for (final (name, end) in <(String, void Function(_Stage))>[
    ('the server entry', (stage) => stage.sessions.value = const []),
    (
      'the connection',
      (stage) =>
          stage.values.of(Setting.isEnabled, server: 'one').value = false,
    ),
    (
      'the choice',
      (stage) => stage.values.of(Setting.pushCarrier).value =
          PushRegistrations.noCarrier,
    ),
  ]) {
    testWidgets('the address goes with $name', (tester) async {
      final stage = await _Stage.open(tester);
      stage.turnOn();
      await stage.give(tester, _address);
      stage.told.clear();
      end(stage);
      expect(stage.push.registered, isEmpty);
      await pumpEventQueue();
      expect(stage.told, ['-$_address']);
    });
  }

  testWidgets('another account gets another address', (tester) async {
    final stage = await _Stage.open(tester);
    stage.turnOn();
    await stage.give(tester, _address);
    final ended = stage.push.ended.length;
    stage.values.of(Setting.account, server: 'one').value = 'other';
    expect(stage.push.ended, hasLength(ended + 1));
    await pumpEventQueue();
    expect(stage.told.last, '-$_address');
  });

  testWidgets('a guest has no address', (tester) async {
    final stage = await _Stage.open(tester, account: null);
    stage.turnOn();
    expect(stage.push.registered, isEmpty);
  });

  testWidgets('tells that the app waits for the reader', (tester) async {
    final stage = await _Stage.open(tester);
    stage.turnOn();
    stage.push.fail(FailedReason.actionRequired, 'one');
    expect(stage.registrations.needsReader, isTrue);
    await stage.give(tester, _address);
    expect(stage.registrations.needsReader, isFalse);
  });
}
