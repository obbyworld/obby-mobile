// Printing is what this program is for.
// ignore_for_file: avoid_print

import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/chat_timeline.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/session.dart';

import '../../test/engine/engine_fixture.dart';
import 'raw_client.dart';

const Map<String, ({int plain, int secure})> _servers = {
  'obby': (plain: 16667, secure: 16697),
  'ergo': (plain: 6667, secure: 6697),
};

/// Checks the connections against the two test servers of `make server`:
///
///     flutter test tool/live_connections/live_connections.dart
void main() {
  setUpAll(drawFrames);

  test('both servers through a cut and a restart', () async {
    final run = DateTime.now().millisecondsSinceEpoch % 100000;
    final channel = '#conn$run';
    final phone = await Phone.start();
    final cables = <String, Cable>{};
    for (final MapEntry(key: id, value: ports) in _servers.entries) {
      final cable = cables[id] = await Cable.to(ports.secure);
      addTearDown(cable.remove);
      phone.addServer(
        id,
        port: cable.port,
        isSecure: true,
        nick: 'connada$run',
        channels: [channel],
      );
    }
    var connections = await phone.connect();

    for (final id in _servers.keys) {
      final session = connections[id]!;
      await session.enter();
      await session.targets.until((it) => it.any((chat) => chat.isChannel));
      print('$id: registered, ${session.state.value.caps.length} capabilities');
    }

    await Future.wait([
      for (final MapEntry(key: id, value: ports) in _servers.entries)
        _talk(
          connections[id]!,
          cables[id]!,
          ports.plain,
          channel,
          run,
          'burst',
        ),
    ]);

    final talkers = <String, List<RawClient>>{};
    for (final MapEntry(key: id, value: ports) in _servers.entries) {
      talkers[id] = [
        // One server takes only 32 connections in ten minutes.
        await RawClient.connect(ports.plain, 'connaway$run'),
      ];
      for (final talker in talkers[id]!) {
        talker.say('JOIN $channel');
        await talker.heard(' 366 ');
      }
    }
    // The app is closed while others talk.
    final closed = phone.restart();
    for (final talker in talkers.values.expand((all) => all)) {
      for (var i = 0; i < 6; i++) {
        talker.say('PRIVMSG $channel :while away $i of ${talker.nick}');
      }
    }
    connections = await closed;
    for (final id in _servers.keys) {
      final session = connections[id]!;
      await session.untilRegistered();
      await _compare(id, session, talkers[id]!.first, channel);
      for (final talker in talkers[id]!) {
        await talker.quit();
      }
      session.send(CommandPart(channel: channel));
      await phone.values
          .of(Setting.joinedChannels, server: id)
          .until((names) => names.isEmpty);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a websocket', () async {
    final phone = await Phone.start()
      ..addServer('one', port: 18080, nick: 'connsocket');
    phone.values.of(Setting.webSocketPath, server: 'one').value = '/';
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.send(
      CommandSend(id: Session.newId(), target: 'connsocket', text: 'hällo'),
    );
    await session.untilSaved('connsocket', (texts) => texts.contains('hällo'));
  });

  test('two accounts on one server, each with a client of its own', () async {
    final run = DateTime.now().millisecondsSinceEpoch % 100000;
    final accounts = <String>[];
    // This has to run after the phone has left.
    addTearDown(() async {
      for (final account in accounts) {
        await _unregister(account, password: 'conn-password-$run');
      }
    });
    final phone = await Phone.start();
    for (final name in ['connada', 'connbob']) {
      phone.addServer(name, port: 6697, isSecure: true, nick: '$name$run');
    }
    // Guests at one address share a history.
    phone.values.of(Setting.host, server: 'connbob').value = '127.0.0.1';
    final connections = await phone.connect();
    final (ada, bob) = (connections['connada']!, connections['connbob']!);
    await ada.enter();
    await bob.enter();
    await _encrypt(ada, bob);
    for (final session in [ada, bob]) {
      session.send(
        CommandRegister(
          registration: Registration(password: 'conn-password-$run'),
        ),
      );
      accounts.add('${session.server}$run');
      // It connects again by itself, now with the account.
      await session.events.firstWhere(
        (events) => events.any((event) => event is ObbyEventLoggedIn),
      );
      await phone.values
          .of(Setting.account, server: session.server)
          .until((account) => account.isNotEmpty);
      await session.state.until((it) => it.phase != .registered);
      final state = await session.state.until((it) => it.phase == .registered);
      print('${session.server}: logged in as ${state.me.account}');
    }
    await _goOnEncrypted(ada, bob, 'as accounts');

    final again = await phone.restart();
    for (final session in again.sessions.value) {
      await session.state.until(
        (it) => it.phase == ConnectionPhase.registered && it.me.account != null,
      );
      expect(session.problem.value, isNull);
    }
    await _goOnEncrypted(again['connada']!, again['connbob']!, 'after a stop');
    await _readTogether(phone, again, '#conn$run', 'conn-password-$run');
    await _checkDisk(phone);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('an encrypted chat between two guests', () async {
    final run = DateTime.now().millisecondsSinceEpoch % 100000;
    // Each address has a history of its own.
    final phone = await Phone.start()
      ..addServer('guest1', port: 16667, nick: 'connada$run')
      ..addServer('guest2', port: 16697, isSecure: true, nick: 'connbob$run');
    final connections = await phone.connect();
    await connections['guest1']!.enter();
    await connections['guest2']!.enter();
    await _encrypt(connections['guest1']!, connections['guest2']!);
    final again = await phone.restart();
    await _goOnEncrypted(again['guest1']!, again['guest2']!, 'after a stop');
    await _checkDisk(phone);
  }, timeout: const Timeout(Duration(minutes: 3)));
}

/// Two people encrypt a chat, and what they said before stays readable.
Future<void> _encrypt(Session ada, Session bob) async {
  final (adaNick, bobNick) = (ada.state.value.me.nick, bob.state.value.me.nick);
  expect(await ada.say(bobNick, 'said in the open'), isNull);
  await ada.encryptWith(bob);
  final waited = Stopwatch()..start();
  expect(await ada.say(bobNick, 'secret at first'), isNull);
  print('the first private text took ${waited.elapsedMilliseconds} ms');
  for (final (session, nick) in [(ada, bobNick), (bob, adaNick)]) {
    await session.untilSaved(nick, (texts) => texts.length > 1);
    expect(await session.texts(nick), ['said in the open', 'secret at first']);
  }
  final chat = await bob.untilEncryption<EncryptionStateEstablished>(adaNick);
  expect(chat.safetyNumber, await ada.safetyNumber());
}

/// The chat is still encrypted after both came back, and waits for the other
/// one before anything private leaves.
Future<void> _goOnEncrypted(Session ada, Session bob, String when) async {
  await ada.untilRegistered();
  await bob.untilRegistered();
  final (adaNick, bobNick) = (ada.state.value.me.nick, bob.state.value.me.nick);
  await ada.untilEncryption<EncryptionStateStopped>(bobNick);
  expect(
    await ada.say(bobNick, 'secret too early'),
    isA<SendFailureWithheld>(),
  );
  final chat = await ada.untilEncryption<EncryptionStateEstablished>(bobNick);
  expect(chat.safetyNumber, await bob.safetyNumber());
  expect(await ada.say(bobNick, 'secret $when'), isNull);
  await bob.untilSaved(adaNick, (texts) => texts.contains('secret $when'));
  expect(await bob.say(adaNick, 'secret answer $when'), isNull);
  await ada.untilSaved(
    bobNick,
    (texts) => texts.contains('secret answer $when'),
  );
  for (final (session, nick) in [(ada, bobNick), (bob, adaNick)]) {
    expect(await _allTexts(session, nick), contains('said in the open'));
  }
}

/// Reads a chat back to its beginning, and asks for what is missing.
Future<List<String>> _allTexts(Session session, String nick) async {
  final chat = session.timelineOf(nick);
  final texts = <String>[];
  var window = await chat.newest();
  while (true) {
    texts.insertAll(0, window.messages.map((row) => row.message.text));
    if (window.older case MissingHere(:final gap)) {
      final answer = await chat.ask(
        HistoryRangeBetween(
          from: HistoryPoint(timeMs: gap.afterMs - 1),
          to: HistoryPoint(timeMs: gap.beforeMs + 1),
        ),
      );
      final said = switch (answer) {
        ObbyEventHistoryPage(:final messages) => '${messages.length} messages',
        ObbyEventHistoryFailed(:final reason) => '${reason.toJson()}',
        _ => fail('no answer'),
      };
      print('${session.server}: asked for a gap and got $said');
      window = await chat.before(ChatTimeline.pastGap(gap));
    } else {
      return texts;
    }
  }
}

/// A channel nobody read starts now, and a second session of the account keeps
/// what the first one has read.
Future<void> _readTogether(
  Phone phone,
  Connections connections,
  String channel,
  String password,
) async {
  Future<int> readIn(Session session) async {
    session.send(CommandJoin(channel: channel));
    bool isRead(TargetSummary chat) =>
        chat.isChannel && chat.readMarker is ReadMarkerAt;
    final chats = await session.targets.until((chats) => chats.any(isRead));
    return (chats.firstWhere(isRead).readMarker as ReadMarkerAt).timeMs;
  }

  final first = connections['connada']!;
  final atMs = await readIn(first);
  T of<T extends Object>(Setting<T> setting) =>
      phone.values.of(setting, server: 'connada').value;
  phone.addServer(
    'second',
    port: of(Setting.port),
    isSecure: true,
    nick: of(Setting.nick),
  );
  // Another host gives it a history of its own.
  phone.values.of(Setting.host, server: 'second').value = '127.0.0.1';
  phone.values.of(Setting.account, server: 'second').value = of(
    Setting.account,
  );
  await phone.savePassword('second', password);
  final second = connections.add('second');
  await second.enter();
  expect(await readIn(second), atMs);
  expect(await readIn(first), atMs);
  print('both sessions have read up to $atMs');
  for (final session in [first, second]) {
    session.send(CommandPart(channel: channel));
  }
}

Future<void> _checkDisk(Phone phone) async {
  await phone.disconnect();
  expect(phone.hasOnDisk('said in the open'), isTrue);
  expect(phone.hasOnDisk('secret'), isFalse);
}

/// Many people talk at once and the link breaks in the middle.
Future<void> _talk(
  Session session,
  Cable cable,
  int port,
  String channel,
  int run,
  String text,
) async {
  final watcher = await RawClient.connect(port, 'connwatch$run');
  watcher.say('JOIN $channel');
  await watcher.heard(' 366 ');
  final talkers = [
    for (var i = 0; i < 3; i++) await RawClient.connect(port, 'conn$i$run'),
  ];
  for (final talker in talkers) {
    talker.say('JOIN $channel');
    await talker.heard(' 366 ');
  }
  for (final talker in talkers) {
    for (var i = 0; i < 12; i++) {
      talker.say('PRIVMSG $channel :$text $i of ${talker.nick}');
    }
  }
  await session.untilSaved(channel, (texts) => texts.length > 15);
  final joins = cable.joins;
  cable.cut();
  await soon(() => cable.joins > joins);
  await session.untilRegistered();
  await watcher.heard(' PRIVMSG $channel ', times: 3 * 12);
  await _compare(session.server, session, watcher, channel);
  for (final talker in [...talkers, watcher]) {
    await talker.quit();
  }
}

/// The saved history has to be what the server says. Ergo can keep two messages
/// of about one millisecond in another order than it sends them.
Future<void> _compare(
  String id,
  Session session,
  RawClient other,
  String channel,
) async {
  final real = await other.historyOf(channel);
  final timeline = session.timelineOf(channel);
  final waited = Stopwatch()..start();
  late HistoryWindow window;
  late List<ChatMessage> ours;
  do {
    window = await timeline.newest(limit: 500);
    ours = [
      for (final row in window.messages)
        if (row.message.kind is MessageKindPrivmsg) row.message,
    ];
    await Future<void>.delayed(const Duration(milliseconds: 50));
  } while (ours.length < real.length &&
      waited.elapsed < const Duration(seconds: 10));
  print(
    '$id: server ${real.length}, saved ${ours.length}, '
    'older edge ${window.older}',
  );
  final saved = [
    for (final ChatMessage(:key, :msgid, :text) in ours)
      (timeMs: key.timeMs, msgid: msgid!, text: text),
  ];
  expect(saved, unorderedEquals(real));
  expect(
    saved.map((it) => it.timeMs).isSorted((a, b) => a.compareTo(b)),
    isTrue,
  );
}

/// Leaves the server without the account we made.
Future<void> _unregister(String account, {required String password}) async {
  // The server keeps the nick for whoever is logged in.
  final client = await RawClient.connect(6667, 'clean$account');
  client
    ..say('NS IDENTIFY $account $password')
    ..say('NS UNREGISTER $account');
  final asked = await client.heard('UNREGISTER $account ');
  client.say('NS UNREGISTER ${asked.split('UNREGISTER ').last}');
  await client.heard('ERROR ');
}
