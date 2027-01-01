import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/push_registrations.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';
import 'package:unifiedpush_platform_interface/data/failed_reason.dart';

import '../app/notification_shade.dart';
import 'connected_session.dart';
import 'engine_fixture.dart';
import 'fake_push.dart';

const _a = 'https://push.example.org/a';
const _b = 'https://push.example.org/b';

/// A server as we see it, and what it knows of us.
final class _Server {
  late final Session session;
  late int engine;
  String? account = 'maya';
  String? key = 'key';
  ConnectionPhase phase = .registered;
  bool refuses = false;
  void Function()? onRead;

  /// The addresses it pushes to, each with its account.
  final Set<String> pushes = {};

  List<ObbyEvent> onSend(Command command) {
    switch (command) {
      case CommandUnregisterPush() when account == null:
        return const [];
      case CommandRegisterPush() when refuses:
        return const [
          ObbyEventServerReply(
            severity: Severity.fail,
            command: 'WEBPUSH',
            code: 'INTERNAL_ERROR',
            context: ['REGISTER'],
            text: 'no',
          ),
        ];
      case CommandRegisterPush(:final endpoint):
        pushes.add('$account $endpoint');
        return [ObbyEventPushRegistered(endpoint: endpoint)];
      case CommandUnregisterPush(:final endpoint):
        pushes.remove('$account $endpoint');
        return [ObbyEventPushUnregistered(endpoint: endpoint)];
      case _:
        return const [];
    }
  }

  ClientState onState(ClientState state) {
    onRead?.call();
    return ClientState(
      phase: phase,
      can: state.can,
      me: LocalUser(
        nick: 'maya',
        account: account,
        modes: '',
        metadata: const {},
      ),
      caps: state.caps,
      confirmsCommands: state.confirmsCommands,
      extendedBans: state.extendedBans,
      isupport: state.isupport,
      bouncerNetworks: state.bouncerNetworks,
      offeredModes: state.offeredModes,
      commands: state.commands,
      bots: state.bots,
      watched: state.watched,
      services: Services(
        openFileHosts: const [],
        tokenServices: const {},
        pushKey: key,
      ),
    );
  }
}

final class _Stage {
  new _(this.tester, this.push, this.shade, this.phone);

  final WidgetTester tester;
  final FakePush push;
  final NotificationShade shade;
  final Phone phone;
  final Map<String, _Server> servers = {};
  final ValueNotifier<List<Session>> sessions = ValueNotifier(const []);
  PushRegistrations? registrations;

  _Server get one => servers['one']!;
  _Server get two => servers['two']!;

  static Future<_Stage> open(
    WidgetTester tester, {
    List<String> servers = const ['one'],
  }) async {
    final stage = _Stage._(
      tester,
      FakePush.install(carriers: ['ntfy', 'other']),
      NotificationShade(tester),
      await Phone.start(),
    );
    for (final name in servers) {
      final server = stage.servers[name] = _Server();
      final (_, session) = await connectedSession(
        tester,
        on: stage.phone,
        server: name,
        onSetUp: (engine) => server.engine = engine,
        onSend: server.onSend,
        onState: server.onState,
      );
      server.session = session;
      stage.sessions.value = [...stage.sessions.value, session];
    }
    addTearDown(() => stage.registrations?.dispose());
    await stage.start();
    return stage;
  }

  /// Again after the app ended.
  Future<void> start() async {
    registrations?.dispose();
    registrations = PushRegistrations(sessions, phone.values, phone.secrets);
    await registrations!.start();
    await settle();
  }

  /// The store writes one secret after the other, so what is on its way there
  /// has arrived when it took ours.
  Future<void> settle() async {
    for (var turn = 0; turn < 5; turn++) {
      await tester.pump(const Duration(milliseconds: 5));
      await pumpEventQueue();
      await phone.secrets.save(
        const SecretId('another', .channelKey),
        const Secret('sesame'),
      );
    }
  }

  ValueNotifier<String> get carrier => phone.values.of(Setting.pushCarrier);
  ValueNotifier<bool> get isOn => phone.values.of(Setting.showNotifications);

  Future<void> turnOn() async {
    carrier.value = 'ntfy';
    isOn.value = true;
    await settle();
  }

  Future<void> give(String address, [String server = 'one']) async {
    push.give(address, server);
    await settle();
  }

  /// The link of [server] ends without a word.
  Future<void> cut(_Server server) async {
    server.phase = .disconnected;
    server.session.handle(LinkChanged(server.engine));
    await settle();
  }

  Future<void> register(_Server server, {String? account = 'maya'}) async {
    await settle();
    server
      ..account = account
      ..phase = .registered;
    server.session.handle(
      Happened(server.engine, const [ObbyEventRegistered(nick: 'maya')]),
    );
    await settle();
  }
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the server gets an address only while the reader wants it', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    stage.isOn.value = true;
    await stage.settle();
    expect(stage.push.registered, isEmpty);

    await stage.turnOn();
    expect(stage.push.registered, {'one': 'key'});
    expect(stage.push.carrier, 'ntfy');
    await stage.give(_a);
    expect(stage.one.pushes, {'maya $_a'});

    // The app there can move us to another address.
    await stage.give(_b);
    expect(stage.one.pushes, {'maya $_b'});

    stage.isOn.value = false;
    await stage.settle();
    expect(stage.push.registered, isEmpty);
    expect(stage.one.pushes, isEmpty);

    // An address that comes too late.
    await stage.give(_a);
    expect(stage.one.pushes, isEmpty);
  });

  for (final (name, address) in [
    ('without encryption', 'http://push.example.org/a'),
    ('of a number in the own network', 'https://192.168.0.1/a'),
    ('of this device', 'https://localhost/a'),
    ('of this device by its number', 'https://[::1]/a'),
    ('with a login', 'https://me@push.example.org/a'),
  ]) {
    testWidgets('an address $name goes to no server', (tester) async {
      final stage = await _Stage.open(tester);
      await stage.turnOn();
      await stage.give(address);
      expect(stage.registrations!.silentServers, ['one']);
      expect(stage.one.pushes, isEmpty);
    });
  }

  for (final (name, end) in <(String, void Function(_Stage))>[
    ('the server entry', (stage) => stage.sessions.value = const []),
    ('the connection', (stage) => stage.one.session.disconnect()),
    (
      'the choice',
      (stage) => stage.carrier.value = PushRegistrations.noCarrier,
    ),
  ]) {
    testWidgets('the address goes with $name', (tester) async {
      final stage = await _Stage.open(tester);
      await stage.turnOn();
      await stage.give(_a);
      end(stage);
      await stage.settle();
      expect(stage.push.registered, isEmpty);
      expect(stage.one.pushes, isEmpty);
    });
  }

  testWidgets('another account gets an address of its own', (tester) async {
    final stage = await _Stage.open(tester);
    final one = stage.one;
    await stage.turnOn();
    await stage.give(_a);
    one.session.logIn(account: 'eve', password: 'secret');
    await stage.settle();
    expect(one.pushes, isEmpty);
    expect(stage.push.registered, isEmpty);

    await stage.register(one, account: 'eve');
    // The app may give the same one again.
    await stage.give(_a);
    expect(one.pushes, isEmpty);
    expect(stage.push.heard.skip(2), [
      'ntfy: +one',
      'ntfy: -one',
      'ntfy: +one',
    ]);
    await stage.give(_b);
    expect(one.pushes, {'eve $_b'});
  });

  testWidgets('a login while we ask who we are gets no address for the one '
      'before', (tester) async {
    final stage = await _Stage.open(tester);
    stage.one.onRead = () {
      stage.one.onRead = null;
      stage.one.session.logIn(account: 'eve', password: 'secret');
    };
    await stage.turnOn();
    expect(stage.push.heard, isEmpty);
  });

  testWidgets('an app that gives the address of another account twice gets '
      'none to the server', (tester) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    stage.one.session.logIn(account: 'eve', password: 'secret');
    await stage.register(stage.one, account: 'eve');
    await stage.give(_a);
    await stage.give(_a);
    expect(stage.one.pushes, isEmpty);
    expect(stage.registrations!.silentServers, ['one']);
  });

  testWidgets('a login on the same connection leaves the address of before to '
      'the next login of its account', (tester) async {
    final stage = await _Stage.open(tester);
    final one = stage.one;
    await stage.turnOn();
    await stage.give(_a);
    one.account = 'eve';
    one.session.handle(
      Happened(one.engine, const [ObbyEventLoggedIn(account: 'eve')]),
    );
    await stage.settle();
    await stage.give(_b);
    expect(one.pushes, {'maya $_a', 'eve $_b'});
    await stage.register(one);
    await stage.give('$_b/2');
    expect(one.pushes, {'eve $_b', 'maya $_b/2'});
  });

  testWidgets('a logout on the same connection leaves the address to the next '
      'login', (tester) async {
    final stage = await _Stage.open(tester);
    final one = stage.one;
    await stage.turnOn();
    await stage.give(_a);
    one.account = null;
    one.session.handle(Happened(one.engine, const [ObbyEventLoggedOut()]));
    await stage.settle();
    expect(stage.push.registered, isEmpty);
    expect(one.pushes, {'maya $_a'});
    stage.isOn.value = false;
    one.account = 'maya';
    one.session.handle(
      Happened(one.engine, const [ObbyEventLoggedIn(account: 'maya')]),
    );
    await stage.settle();
    expect(one.pushes, isEmpty);
  });

  testWidgets('turned off right after another login, the address waits for the '
      'account that gave it', (tester) async {
    final stage = await _Stage.open(tester);
    final one = stage.one;
    await stage.turnOn();
    await stage.give(_a);
    one.account = 'eve';
    one.session.handle(
      Happened(one.engine, const [ObbyEventLoggedIn(account: 'eve')]),
    );
    stage.isOn.value = false;
    await stage.settle();
    expect(one.pushes, {'maya $_a'});
    await stage.register(one);
    expect(one.pushes, isEmpty);
  });

  testWidgets('an address that comes back stays in what the server has', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    stage.isOn.value = false;
    await stage.settle();
    await stage.turnOn();
    await stage.give(_a);
    expect(stage.one.pushes, {'maya $_a'});
    stage.isOn.value = false;
    await stage.settle();
    expect(stage.one.pushes, isEmpty);
  });

  testWidgets('an address that its app ends goes from the server', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    stage.push.end('one');
    await stage.settle();
    expect(stage.one.pushes, isEmpty);
    expect(stage.registrations!.silentServers, ['one']);
    expect(stage.push.heard, ['ntfy: +one']);

    await stage.register(stage.one);
    await stage.give(_b);
    expect(stage.one.pushes, {'maya $_b'});
  });

  testWidgets('another host with the same key does not get the address', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    final one = stage.one;
    await stage.turnOn();
    await stage.give(_a);
    stage.phone.values.of(Setting.host, server: 'one').value = 'other.test';
    one.session.useSettings();
    await stage.settle();
    expect(one.pushes, isEmpty);
    await stage.register(one);
    expect(one.pushes, isEmpty);
    await stage.give(_b);
    expect(one.pushes, {'maya $_b'});
  });

  testWidgets('another app gets the servers once the one before lost all', (
    tester,
  ) async {
    final stage = await _Stage.open(tester, servers: ['one', 'two']);
    await stage.turnOn();
    await stage.give(_a);
    await stage.give(_b, 'two');
    await stage.cut(stage.two);
    stage.push.heard.clear();
    stage.carrier.value = 'other';
    await stage.settle();
    expect(stage.push.heard, ['ntfy: -one', 'ntfy: -two', 'other: +one']);
    expect(stage.one.pushes, isEmpty);

    // It could not hear it, so it does with the next login.
    expect(stage.two.pushes, {'maya $_b'});
    await stage.register(stage.two);
    await stage.give('$_b/2', 'two');
    expect(stage.push.heard.last, 'other: +two');
    expect(stage.two.pushes, {'maya $_b/2'});
  });

  testWidgets('the app that an earlier run left goes before another comes', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    stage.registrations!.dispose();
    stage.registrations = null;
    stage.carrier.value = 'other';
    await stage.start();
    expect(stage.push.heard.skip(1), ['ntfy: -one', 'other: +one']);
  });

  for (final restarts in [false, true]) {
    testWidgets('a server that we could not tell forgets the address with the '
        'next login, after a restart: $restarts', (tester) async {
      final stage = await _Stage.open(tester);
      await stage.turnOn();
      await stage.give(_a);
      await stage.cut(stage.one);
      stage.isOn.value = false;
      await stage.settle();
      if (restarts) await stage.start();
      expect(stage.one.pushes, {'maya $_a'});
      expect(stage.phone.values.file.content.toString(), isNot(contains(_a)));

      await stage.register(stage.one, account: 'eve');
      expect(stage.one.pushes, {'maya $_a'});
      await stage.register(stage.one);
      expect(stage.one.pushes, isEmpty);
      stage.one.pushes.add('maya $_a');
      await stage.register(stage.one);
      expect(stage.one.pushes, isNotEmpty, reason: 'it was confirmed');
    });
  }

  testWidgets('a server entry that goes while it is away has no address left', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    await stage.cut(stage.one);
    await stage.start();
    expect(stage.push.registered, isNotEmpty);
    stage.sessions.value = const [];
    await stage.settle();
    expect(stage.push.registered, isEmpty);
  });

  testWidgets('the same address after a restart stays all the time', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    await stage.start();
    expect(stage.one.pushes, {'maya $_a'});
    expect(stage.push.registered, {'one': 'key'});
    await stage.give(_a);
    expect(stage.one.pushes, {'maya $_a'});
    expect(stage.push.heard, isNot(contains('ntfy: -one')));
    expect(stage.push.listeners, 1);
  });

  testWidgets('an address that we cannot save goes to no server', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    stage.phone.keyStore.refused = .pushAddresses;
    await stage.give(_a);
    await stage.register(stage.one);
    expect(stage.one.pushes, isEmpty);
    stage.phone.keyStore.refused = null;
    await stage.register(stage.one);
    expect(stage.one.pushes, {'maya $_a'});
  });

  testWidgets('notifications that the system refuses are off', (tester) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    Future<void> visitSettings({required bool allows}) async {
      stage.shade.allows = allows;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await stage.settle();
    }

    await visitSettings(allows: false);
    expect(stage.one.pushes, isEmpty);
    expect(stage.push.registered, isEmpty);
    expect(stage.registrations!.silentServers, isEmpty);
    await stage.start();
    expect(stage.push.registered, isEmpty);
    await visitSettings(allows: true);
    expect(stage.push.registered, {'one': 'key'});
  });

  testWidgets('an app that was removed leaves no address at the server', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    stage.push.carriers.remove('ntfy');
    await stage.start();
    expect(stage.one.pushes, isEmpty);
    expect(stage.push.registered, isEmpty);
    stage.push.carriers.add('ntfy');
    await stage.start();
    expect(stage.push.registered, {'one': 'key'});
  });

  testWidgets('only a server that we know to be silent is called so', (
    tester,
  ) async {
    final stage = await _Stage.open(tester, servers: ['one', 'two']);
    List<String> silent() => stage.registrations!.silentServers;
    expect(silent(), isEmpty);
    await stage.turnOn();
    expect(silent(), isEmpty, reason: 'we wait for the addresses');
    stage.one.refuses = true;
    await stage.give(_a);
    await stage.give(_b, 'two');
    expect(silent(), ['one']);
    await stage.cut(stage.one);
    await stage.cut(stage.two);
    expect(silent(), ['one']);

    stage.one.refuses = false;
    await stage.register(stage.one);
    stage.two.key = null;
    await stage.register(stage.two);
    expect(silent(), ['two']);
    stage.two.key = 'key';
    await stage.register(stage.two);
    expect(silent(), isEmpty);
  });

  testWidgets('a server that never got an address is silent while it is away', (
    tester,
  ) async {
    final stage = await _Stage.open(tester, servers: ['one', 'two']);
    await stage.turnOn();
    await stage.give(_b, 'two');
    await stage.cut(stage.one);
    await stage.cut(stage.two);
    expect(stage.registrations!.silentServers, ['one']);
    stage.isOn.value = false;
    expect(stage.registrations!.silentServers, isEmpty);
  });

  testWidgets('a guest has no address', (tester) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    await stage.give(_a);
    stage.one.session.goOnAsGuest();
    await stage.register(stage.one, account: null);
    expect(stage.one.pushes, isEmpty);
    expect(stage.push.registered, isEmpty);
    expect(stage.registrations!.silentServers, ['one']);
  });

  testWidgets('tells that the app waits for the reader', (tester) async {
    final stage = await _Stage.open(tester);
    await stage.turnOn();
    stage.push.fail(FailedReason.actionRequired, 'one');
    expect(stage.registrations!.needsReader, isTrue);
    await stage.give(_a);
    expect(stage.registrations!.needsReader, isFalse);
  });
}
