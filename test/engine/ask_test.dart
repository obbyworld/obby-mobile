import 'dart:isolate';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/session.dart';

import 'engine_fixture.dart';
import 'scripted_server.dart';

const _offers = 'batch draft/chathistory message-tags server-time';
const _noon = '2026-01-01T12:00:00.000Z';
final int _noonMs = DateTime.parse(_noon).millisecondsSinceEpoch;

final _beforeNoon = HistoryRangeBefore(at: HistoryPoint(timeMs: _noonMs));

/// Answers what the engine asks for by itself, and lets [onAsked] answer us.
bool Function(ScriptedClient, String) _history(
  void Function(ScriptedClient client) onAsked,
) => (client, line) {
  if (!line.contains('CHATHISTORY')) return false;
  if (line.contains('BEFORE')) {
    onAsked(client);
  } else if (line.contains('LATEST')) {
    _sayPage(client, []);
  }
  return true;
};

void _sayPage(ScriptedClient client, List<String> texts) {
  client.say(':irc.test BATCH +page chathistory #tea');
  for (final (minute, text) in texts.indexed) {
    client.say(
      '@batch=page;msgid=$text;time=2026-01-01T11:0$minute:00.000Z '
      ':bob!u@h PRIVMSG #tea :$text',
    );
  }
  client.say(':irc.test BATCH -page');
}

void main() {
  setUpAll(drawFrames);

  late Phone phone;
  late Connections connections;

  Future<Session> joinTeaOn(
    ScriptedServer server, {
    required bool keepsHistory,
  }) async {
    phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    phone.values.of(Setting.keepHistory).value = keepsHistory;
    connections = await phone.connect();
    final session = connections['one']!;
    await session.targets.until((targets) => targets.isNotEmpty);
    await session.untilRegistered();
    return session;
  }

  Future<Session> joinTea(
    void Function(ScriptedClient client) onAsked, {
    String? offers = _offers,
    bool keepsHistory = true,
  }) async {
    final server = await ScriptedServer.start(
      offers: offers,
      answer: _history(onAsked),
    );
    return await joinTeaOn(server, keepsHistory: keepsHistory);
  }

  Future<SendFailure> failureOf(Session session) async =>
      (await session.timelineOf('#tea').ask(_beforeNoon)
              as ObbyEventHistoryFailed)
          .reason;

  for (final keepsHistory in [true, false]) {
    test('a page is saved when we get it, '
        '${keepsHistory ? 'on the disk' : 'in the memory'}', () async {
      final session = await joinTea(
        (client) => _sayPage(client, ['breakfast', 'lunch']),
        keepsHistory: keepsHistory,
      );
      final chat = session.timelineOf('#Tea');
      for (final _ in ['new', 'known']) {
        final page = await chat.ask(_beforeNoon) as ObbyEventHistoryPage;
        expect(page.isEmpty, isFalse);
        expect(await session.texts('#tea'), ['breakfast', 'lunch']);
      }
      expect(phone.hasOnDisk('breakfast'), keepsHistory);
    });

    test('an empty page is an answer, '
        '${keepsHistory ? 'on the disk' : 'in the memory'}', () async {
      final session = await joinTea(
        (client) => _sayPage(client, []),
        keepsHistory: keepsHistory,
      );
      final page = await session.timelineOf('#tea').ask(_beforeNoon);
      expect((page as ObbyEventHistoryPage).isEmpty, isTrue);
    });
  }

  for (final keepsHistory in [true, false]) {
    test('page after page leads to the beginning, '
        '${keepsHistory ? 'on the disk' : 'in the memory'}', () async {
      const step = Duration(milliseconds: 1);
      final all = [
        for (var i = 0; i < 10; i++)
          (time: DateTime.parse(_noon).add(step * i), text: 'm$i'),
      ];
      final server = await ScriptedServer.start(
        offers: _offers,
        answer: (client, line) {
          if (!line.contains('CHATHISTORY')) return false;
          final [_, range, _, from, most] = line.split(' ');
          if (range == 'TARGETS') return true;
          final time = DateTime.tryParse(from.split('=').last);
          final asked = [
            for (final said in all)
              if (time == null || said.time.isBefore(time)) said,
          ];
          final page = asked.skip(max(0, asked.length - int.parse(most)));
          client.say(':irc.test BATCH +page chathistory #tea');
          for (final (:time, :text) in page) {
            client.say(
              '@batch=page;msgid=$text;time=${time.toIso8601String()} '
              ':bob!u@h PRIVMSG #tea :$text',
            );
          }
          client.say(':irc.test BATCH -page');
          return true;
        },
      );
      final chat = (await joinTeaOn(
        server,
        keepsHistory: keepsHistory,
      )).timelineOf('#tea');

      await chat.ask(const HistoryRangeLatest(), limit: 3);
      while (true) {
        final HistoryWindow(:messages, :older) = await chat.newest();
        expect(older, isA<NothingSaved>());
        final oldest = messages.first.message.key.timeMs;
        final page = await chat.ask(
          HistoryRangeBefore(at: HistoryPoint(timeMs: oldest)),
          limit: 3,
        );
        if ((page as ObbyEventHistoryPage).isEmpty) break;
      }
      final HistoryWindow(:messages, :older) = await chat.newest();
      expect(
        [for (final row in messages) row.message.text],
        [for (final (time: _, :text) in all) text],
      );
      expect(older, isA<NothingSaved>());
    });
  }

  test(
    'a range that makes no sense is an error, and the next one works',
    () async {
      final session = await joinTea((client) => _sayPage(client, []));
      final chat = session.timelineOf('#tea');
      await expectLater(
        chat.ask(const HistoryRangeBefore(at: HistoryPoint(timeMs: -1))),
        throwsA(isA<RemoteError>()),
      );
      expect(await chat.ask(_beforeNoon), isA<ObbyEventHistoryPage>());
    },
  );

  test('says why there is no page', () async {
    final session = await joinTea(
      (client) => client.say(
        ':irc.test FAIL CHATHISTORY MESSAGE_ERROR BEFORE #tea :Try later',
      ),
    );
    expect(await failureOf(session), isA<SendFailureRefused>());
    session.disconnect();
    await session.state.until((it) => it.phase == ConnectionPhase.disconnected);
    expect(await failureOf(session), isA<SendFailureDisconnected>());
  });

  test('a server without history says so at once', () async {
    final session = await joinTea((_) {}, offers: null);
    expect(await failureOf(session), isA<SendFailureMissingCapability>());
  });

  test('stops waiting when the connection is lost', () async {
    final session = await joinTea((client) => client.hangUp());
    expect(await failureOf(session), isA<SendFailureDisconnected>());
  });

  test('stops waiting when the server is removed', () async {
    Future<void>? forgetting;
    final session = await joinTea(
      (_) => forgetting = connections.forget('one'),
    );
    expect(await failureOf(session), isA<SendFailure>());
    expect(await failureOf(session), isA<SendFailure>());
    await forgetting;
  });
}
