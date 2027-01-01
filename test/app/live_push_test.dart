import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/secrets/push_addresses.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

import '../engine/engine_fixture.dart';
import '../engine/fake_push.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';
import 'notification_shade.dart';
import 'saved_app.dart';

const _tea = '["one","#tea"]';
const _bob = '["one","bob"]';
const _carol = '["one","carol"]';

String _line(
  int minute,
  String text, {
  String from = 'bob',
  String to = 'maya',
  String? id,
  int second = 0,
}) =>
    '@msgid=${id ?? 'p$minute-$second'};'
    'time=2026-03-02T09:0$minute:0$second.000Z '
    ':$from!u@h PRIVMSG $to :$text';

/// Another device has read the chat with bob.
String _readAt(int minute) =>
    ':irc.test MARKREAD bob timestamp=2026-03-02T09:0$minute:00.000Z';

/// A closed app that server 'one' may push to, as an earlier run left it.
final class _Stage {
  new _(this.tester, this.server, this.folders);

  final WidgetTester tester;
  final ScriptedServer server;
  final AppFolders folders;
  final LockableKeyStore keys = LockableKeyStore();
  final FakePush push = FakePush.install(carrier: 'carrier');
  late final NotificationShade shade = NotificationShade(tester);

  ObbyAppState get app => tester.state(find.byType(ObbyApp));

  static Future<_Stage> open(
    WidgetTester tester, {
    HistoryServer? history,
    void Function(ValueStore values)? change,
    bool hasWindow = false,
  }) async {
    final server = await ScriptedServer.start(
      offers: '${HistoryServer.offers} draft/read-marker',
      answer: (history ?? HistoryServer()).answer,
    );
    final folders = await phoneOn(
      server.port,
      change: (values) {
        values.of(Setting.showNotifications).value = true;
        values.of(Setting.pushCarrier).value = 'carrier';
        values.of(Setting.openChat, server: 'one').value = '#tea';
      },
    );
    final stage = _Stage._(tester, server, folders)..shade;
    FlutterSecureStoragePlatform.instance = stage.keys;
    final values = ValueStore.open(folders.values);
    final secrets = await SecretStore.open(
      folders.secretNames,
      isFreshInstall: false,
    );
    final given = PushAddresses('one', secrets);
    await given.load();
    await given.add((
      host: networkOf(values, 'one').address,
      account: 'maya',
      login: '',
      url: 'https://push.example.org/a',
    ));
    if (change != null) await saveValues(folders, change);
    await tester.open(folders, hasWindow: hasWindow);
    return stage;
  }

  /// Ends when the phone may sleep again, and then the app is closed.
  Future<void> bring(List<String> lines) async {
    await lines.map((line) => push.bring('one', line)).wait;
    expect(app.startup, isNull);
    await tester.pump();
  }

  Iterable<String> get chats => [
    for (final chat in app.startup!.connections!['one']!.targets.value)
      chat.name,
  ];

  Iterable<String> get says => shade.shown.values.expand((it) => it.says);

  Future<void> openWindow() async {
    addTearDown(() => _turn(.resumed));
    [AppLifecycleState.hidden, AppLifecycleState.inactive].forEach(_turn);
    await tester.until(() => hasJoined(server, '#tea'));
  }

  void _turn(AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  bool isOnDisk(String text) => folders.settings
      .listSync(recursive: true)
      .whereType<File>()
      .any((file) => _read(file).contains(text));

  /// The app deletes some of its files while it closes.
  String _read(File file) {
    try {
      return latin1.decode(file.readAsBytesSync());
    } on PathNotFoundException {
      return '';
    }
  }
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  Finder said(String text) => find.textContaining(text, findRichText: true);

  testWidgets('a push shows without a connection, each message once', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.bring([_line(3, 'third')]);
    expect(stage.shade.shown.keys, [_bob]);
    expect(stage.shade.sounds, 1);
    await stage.bring([_line(1, 'first')]);
    expect(stage.says, ['bob: first', 'bob: third']);

    final sounds = stage.shade.sounds;
    await stage.bring([_line(3, 'third')]);
    expect(stage.says, ['bob: first', 'bob: third']);
    expect(stage.shade.sounds, sounds);
    await stage.bring([_line(2, 'second')]);
    expect(stage.says, ['bob: first', 'bob: second', 'bob: third']);

    await stage.bring([
      ':irc.test MARKREAD bob timestamp=2026-03-02T09:05:00.000Z',
      _line(5, 'fifth'),
      _line(4, 'fourth'),
    ]);
    expect(stage.shade.shown, isEmpty);
    expect(stage.server.clients, isEmpty);
  });

  testWidgets('a push soon after another makes no second sound', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.bring([_line(1, 'hello')]);
    // Longer than all chats together stay quiet.
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    await stage.bring([_line(1, 'you there?', second: 4)]);
    expect(stage.says, ['bob: hello', 'bob: you there?']);
    expect(stage.shade.sounds, 1);
  });

  testWidgets('a push leaves what an earlier one showed without a history', (
    tester,
  ) async {
    final stage = await _Stage.open(
      tester,
      change: (values) => values.of(Setting.keepHistory).value = false,
    );
    await stage.bring([_line(1, 'hello')]);
    await stage.bring([_line(2, 'psst', from: 'carol')]);
    expect(stage.says, ['bob: hello', 'carol: psst']);
  });

  testWidgets('what was read elsewhere goes, however slow the phone lists it', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.bring([
      _line(1, 'hello'),
      _line(2, 'psst', from: 'carol'),
      _line(3, 'maya: tea?', to: '#tea'),
    ]);
    expect(stage.shade.shown.keys, unorderedEquals([_bob, _carol, _tea]));
    stage.shade.listsAfter = const Duration(milliseconds: 500);
    await stage.bring([
      ':irc.test MARKREAD bob timestamp=2026-03-02T09:05:00.000Z',
    ]);
    expect(stage.shade.shown.keys, unorderedEquals([_carol, _tea]));
  });

  testWidgets('the copy of the server takes the place of a pushed one', (
    tester,
  ) async {
    final history = HistoryServer();
    final stage = await _Stage.open(tester, history: history);
    await stage.bring([_line(1, 'maya: the milk is', to: '#tea', id: 'm1')]);
    expect(stage.shade.shown.keys, [_tea]);

    history.said.addAll([
      (
        id: 'm0',
        time: DateTime.utc(2026, 3, 2, 9, 2),
        nick: 'carol',
        text: 'who has milk?',
      ),
      (
        id: 'm1',
        time: DateTime.utc(2026, 3, 2, 9, 3),
        nick: 'bob',
        text: 'maya: the milk is in the fridge',
      ),
    ]);
    await stage.openWindow();
    await tester.until(
      () => [
        'who has milk',
        'in the fridge',
      ].every((text) => said(text).evaluate().isNotEmpty),
    );
    expect(said('the milk is'), findsOneWidget);
    expect(
      tester.getTopLeft(said('who has milk')).dy,
      lessThan(tester.getTopLeft(said('in the fridge')).dy),
    );
    expect(stage.shade.sounds, 1);
    await tester.leave();
  });

  testWidgets('an encrypted push says only that something came', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.bring([_line(1, '?obe2ee:')]);
    expect(stage.says, ['bob: New message']);
    expect(stage.isOnDisk('obe2ee'), isFalse);
  });

  testWidgets('one that we cannot read stays until the chat is read', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.bring([_line(1, '?obe2ee:')]);
    await stage.bring([_line(2, 'psst', from: 'carol')]);
    expect(stage.says, ['bob: New message', 'carol: psst']);
    await stage.bring([_readAt(2)]);
    expect(stage.says, ['carol: psst']);
  });

  testWidgets('a chat without a history that is read elsewhere is over', (
    tester,
  ) async {
    final stage = await _Stage.open(
      tester,
      change: (values) => values.of(Setting.keepHistory).value = false,
    );
    await stage.bring([_line(3, 'hello')]);
    await stage.bring([_readAt(2)]);
    expect(stage.says, ['bob: hello']);
    await stage.bring([_readAt(3)]);
    expect(stage.says, isEmpty);
    expect(stage.isOnDisk('bob'), isFalse);
  });

  testWidgets('a chat that is read elsewhere does not begin here', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.bring([_readAt(1), _line(1, 'hello', from: 'carol')]);
    expect(stage.isOnDisk('carol'), isTrue);
    expect(stage.isOnDisk('bob'), isFalse);
    await stage.openWindow();
    expect(stage.chats, unorderedEquals(['#tea', 'carol']));
    await tester.leave();
  });

  testWidgets('a closed chat that is read elsewhere stays closed', (
    tester,
  ) async {
    final closedAt = DateTime.utc(2026, 3, 2, 9, 2);
    final stage = await _Stage.open(
      tester,
      change: (values) =>
          values.of(Setting.closedAtMs, server: 'one', chat: 'bob').value =
              closedAt.millisecondsSinceEpoch,
    );
    await stage.bring([_line(1, 'hello')]);
    await stage.bring([_readAt(1)]);
    expect(stage.shade.shown, isEmpty);
    await stage.openWindow();
    await tester.until(() => !stage.chats.contains('bob'));
    await stage.push.bring('one', _readAt(3));
    await stage.push.bring('one', _line(4, 'psst', from: 'carol'));
    await tester.until(() => stage.chats.contains('carol'));
    expect(stage.chats, unorderedEquals(['#tea', 'carol']));
    await tester.leave();
  });

  testWidgets('an app that is open takes a push into its connection', (
    tester,
  ) async {
    final stage = await _Stage.open(tester, hasWindow: true);
    await tester.until(() => hasJoined(stage.server, '#tea'));
    await stage.push.bring('one', _line(1, 'hello', to: '#tea'));
    await tester.until(() => said('hello').evaluate().isNotEmpty);
    expect(stage.server.clients, hasLength(1));
    expect(stage.server.clients.single.heard.join(), isNot(contains('QUIT')));
    await tester.leave();
  });

  testWidgets('a locked phone shows nothing', (tester) async {
    final stage = await _Stage.open(tester);
    stage.keys.isLocked = true;
    await stage.bring([_line(1, 'hello')]);
    expect(stage.shade.shown, isEmpty);
    stage.keys.isLocked = false;
    await stage.bring([_line(2, 'again')]);
    expect(stage.says, ['bob: again']);
  });

  testWidgets('an invitation shows nothing', (tester) async {
    final stage = await _Stage.open(tester);
    await stage.bring([
      '@time=2026-03-02T09:01:00.000Z :bob!u@h INVITE maya :#coffee',
    ]);
    expect(stage.shade.shown, isEmpty);
  });

  testWidgets('a push that nobody may open shows nothing', (tester) async {
    final stage = await _Stage.open(tester);
    await stage.push.bring('one', _line(1, 'hello'), opens: false);
    await stage.bring([_line(2, 'mine')]);
    expect(stage.says, ['bob: mine']);
  });

  for (final (name, change) in <(String, void Function(ValueStore values))>[
    (
      'another login',
      (values) => values.of(Setting.account, server: 'one').value = 'carol',
    ),
    (
      'another host',
      (values) => values.of(Setting.host, server: 'one').value = '127.0.0.1',
    ),
    (
      'the server is off',
      (values) => values.of(Setting.isEnabled, server: 'one').value = false,
    ),
    (
      'notifications are off',
      (values) => values.of(Setting.showNotifications).value = false,
    ),
    (
      'nobody shall bring them',
      (values) => values.of(Setting.pushCarrier).value = 'none',
    ),
    ('the server is gone', (values) => values.of(Setting.servers).value = []),
  ]) {
    testWidgets('a late push is dropped: $name', (tester) async {
      final stage = await _Stage.open(tester, change: change);
      await stage.bring([_line(1, 'hello')]);
      expect(stage.shade.shown, isEmpty);
      expect(stage.isOnDisk('hello'), isFalse);
    });
  }
}
