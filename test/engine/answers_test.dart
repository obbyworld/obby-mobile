import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';

import 'engine_fixture.dart';
import 'scripted_server.dart';

/// We are ada, an op of #tea, where bob is too. [onLine] answers a line of ours
/// that starts with a word it knows.
Future<(ScriptedServer, Session)> _opOfTea(
  Map<String, List<String> Function(String line)> onLine, {
  String? offers,
}) async {
  final server = await ScriptedServer.start(
    offers: offers,
    answer: (client, line) {
      final isLabeled = line.startsWith('@');
      final split = isLabeled ? line.indexOf(' ') + 1 : 0;
      final (label, rest) = (line.substring(0, split), line.substring(split));
      for (final MapEntry(key: start, value: answers) in onLine.entries) {
        if (!rest.startsWith(start)) continue;
        for (final answer in answers(rest)) {
          client.say('$label$answer');
        }
        return true;
      }
      return false;
    },
  );
  final phone = await Phone.start()
    ..addServer('one', port: server.port, channels: ['#tea']);
  final session = (await phone.connect())['one']!;
  await session.untilRegistered();
  await session.targets.until((targets) => targets.length == 1);
  server.clients.single.say(':irc.test MODE #tea +o ada');
  final us = session.detailsOf('#tea', 'ada')..addListener(() {});
  await us.until((us) => us?.member.prefixes == '@');
  return (server, session);
}

String? _codeOf(Answer answer) => switch (answer.event) {
  ObbyEventRawLine(:final message) => message.command,
  _ => null,
};

void main() {
  setUpAll(drawFrames);

  group('a server that does not say how a command ended', () {
    test('has kicked when they are gone, whatever else it says', () async {
      final (_, session) = await _opOfTea({
        'KICK': (_) => [
          ':eve!u@h MODE #tea +m',
          ':irc.test 324 ada #tea +m',
          ':irc.test 404 ada #tea :Cannot send to channel',
          ':ada!u@h KICK #tea bob',
        ],
      });
      expect((await session.kick('#tea', 'bob')).worked, isTrue);
    });

    test('has not kicked who is still here', () async {
      final (_, session) = await _opOfTea({
        'KICK': (_) => [':irc.test NOTICE ada :You may not kick bob'],
      });
      final answer = await session.kick('#tea', 'bob');
      expect(answer.worked, isFalse);
      expect(answer.event, isA<ObbyEventModelChanged>());
    });

    test('says why, and not why something else failed', () async {
      final (_, session) = await _opOfTea({
        'KICK': (_) => [
          ':irc.test 401 ada eve :No such nick',
          ':irc.test 404 ada #tea :Cannot send to channel',
          ':irc.test 482 ada #coffee :Not an operator there',
          ':irc.test 482 ada #tea :Not an operator',
        ],
      });
      final answer = await session.kick('#tea', 'bob');
      expect(answer.worked, isFalse);
      expect((answer.event! as ObbyEventRawLine).message.params, [
        'ada',
        '#tea',
        'Not an operator',
      ]);
    });

    test('has not done what it refused, whatever others did', () async {
      final (_, session) = await _opOfTea({
        'KICK': (_) => [
          ':bob!u@h NICK bobby',
          ':irc.test 401 ada bob :No such nick',
        ],
        'TOPIC': (_) => [
          ':eve!u@h TOPIC #tea :theirs',
          ':irc.test 482 ada #tea :Not an operator',
        ],
      });
      final kicked = await session.kick('#tea', 'bob');
      expect((kicked.worked, _codeOf(kicked)), (false, '401'));
      final topic = await session.setTopic('#tea', 'ours');
      expect((topic.worked, _codeOf(topic)), (false, '482'));
    });

    test('has given and taken a rank when they have it or not', () async {
      final (_, session) = await _opOfTea({
        'MODE #tea +v': (line) => [
          ':irc.test 404 ada #tea :Cannot send to channel',
          ':ada!u@h $line',
        ],
        'MODE #tea -v': (_) => [':eve!u@h MODE #tea +m'],
      });
      final details = session.detailsOf('#tea', 'bob')..addListener(() {});
      final bob = await details.until((bob) => bob != null);
      final voice = bob!.ranks.firstWhere((it) => it.mode == 'v');
      Future<bool> change({required bool give}) async =>
          (await session.changeRank('#tea', 'bob', voice, give: give)).worked;
      expect(await change(give: true), isTrue);
      expect(await change(give: false), isFalse);
    });

    test('has the new topic, or says who refused it', () async {
      final (_, session) = await _opOfTea({
        'TOPIC #tea new': (line) => [
          ':eve!u@h MODE #tea +m',
          ':ada!u@h TOPIC #tea :new',
        ],
        'TOPIC': (_) => [':irc.test 482 ada #tea :Not an operator'],
      });
      expect((await session.setTopic('#tea', 'new')).worked, isTrue);
      expect(_codeOf(await session.setTopic('#tea', 'other')), '482');
    });

    test('has invited whom it names', () async {
      final (_, session) = await _opOfTea({
        'INVITE carl': (_) => [
          ':irc.test 401 ada eve :No such nick',
          ':irc.test 341 ada carl #tea',
        ],
        'INVITE': (_) => [':irc.test 443 ada bob #tea :is already on channel'],
      });
      expect((await session.invite('#tea', 'carl')).worked, isTrue);
      expect(_codeOf(await session.invite('#tea', 'bob')), '443');
    });

    test('gets all lines of modes at once', () async {
      final heard = <String>[];
      final (server, session) = await _opOfTea({
        'MODE #tea +i': (line) {
          heard.add(line);
          return const [];
        },
        'MODE #tea +m': (line) {
          heard.add(line);
          return [
            ':irc.test 472 ada m :is unknown mode char to me',
            ':ada!u@h MODE #tea +i',
          ];
        },
      });
      server.clients.single.say(
        ':irc.test 005 ada MODES=1 CHANMODES=b,k,l,imnt :are supported',
      );
      await session.state.until((it) => it.isupport.containsKey('CHANMODES'));
      final modes = session.state.value.offeredModes;
      NamedMode mode(String letter) =>
          modes.firstWhere((it) => it.letter == letter);
      final refused = await session.changeModes('#tea', {
        mode('i'): 'on',
        mode('m'): 'on',
      });
      expect(heard, hasLength(2));
      expect(refused.keys.map((it) => it.letter), ['m']);
      expect(refused.values.single, isA<ObbyEventRawLine>());
    });
  });

  test(
    'a server that is done without a word has not kicked who is still here',
    () async {
      final (_, session) = await _opOfTea({
        'KICK': (_) => [':irc.test ACK'],
      }, offers: 'labeled-response batch');
      expect((await session.kick('#tea', 'bob')).worked, isFalse);
    },
  );

  group('a list of bans', () {
    late List<String> list;
    setUp(() => list = ['old!*@*']);

    /// Says that it is done with every line. [spells] makes an entry of a mask,
    /// or drops it without a word, as ObbyIRCd does.
    Future<Session> bansOf(String? Function(String mask) spells) async {
      final (_, session) = await _opOfTea({
        'MODE #tea +b ': (line) {
          final entry = spells(line.split(' ').last);
          if (entry != null && !list.contains(entry)) list.add(entry);
          return [':irc.test ACK'];
        },
        'MODE #tea -b ': (line) {
          list.remove(spells(line.split(' ').last));
          return [':irc.test ACK'];
        },
        'MODE #tea b': (_) => [
          for (final mask in list) ':irc.test 367 ada #tea $mask',
          ':irc.test 368 ada #tea :End',
        ],
      }, offers: 'labeled-response batch');
      return session;
    }

    test('lacks what was dropped without a word', () async {
      final session = await bansOf((_) => null);
      final added = await session.changeMask('#tea', 'b', '~foo:x', set: true);
      expect(added.worked, isFalse);
      expect(added.event, isA<ObbyEventMasksListed>());
      final removed = await session.changeMask(
        '#tea',
        'b',
        'old!*@*',
        set: false,
      );
      expect(removed.worked, isFalse);
      expect(removed.event, isA<ObbyEventMasksListed>());
    });

    test('has an entry that was there, or that is spelled anew', () async {
      final session = await bansOf(
        (mask) => mask.toLowerCase().replaceFirst('~q:', '~quiet:'),
      );
      for (final mask in ['OLD!*@*', '~q:bob!*@*']) {
        final (:worked, :event) = await session.changeMask(
          '#tea',
          'b',
          mask,
          set: true,
        );
        expect(worked, isTrue, reason: mask);
        expect((event! as ObbyEventMasksListed).masks, hasLength(list.length));
      }
      expect(list, ['old!*@*', '~quiet:bob!*@*']);
    });
  });
}
