import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';

import '../../../tool/demo/channels.dart';

Person _person({String? away}) => Person(
  nick: 'ines',
  bot: false,
  operator: false,
  metadata: const {},
  away: away,
);

Watched _watched({required bool online}) =>
    Watched(nick: 'ines', online: online);

void main() {
  test('only the first channel sign goes, and only when a name is left', () {
    expect(titleOf(sampleTarget('#obby')), 'obby');
    expect(titleOf(sampleTarget('##obby')), '#obby');
    expect(titleOf(sampleTarget('#')), '#');
    expect(titleOf(sampleTarget('^lounge')), 'lounge');
    expect(titleOf(sampleTarget('#a', metadata: {'display-name': ' '})), 'a');
  });

  test('a hidden character in a name shows, so no name can pass for another '
      'one', () {
    String title(String name) =>
        titleOf(sampleTarget('#a', metadata: {'display-name': name}));
    expect(title('Sta\u200Bff'), 'Sta\uFFFDff');
    expect(title('\u202EA\nB\x02'), '\uFFFDA\uFFFDB\uFFFD');
    expect(titleOf(sampleTarget('#sta\u2060ff')), 'sta\uFFFDff');
    expect(title('👨\u200D👩\u200D👧'), '👨\u200D👩\u200D👧');
  });

  test('a topic loses its codes and hidden characters and is cut', () {
    final target = sampleTarget(
      '#a',
      topic: '\x0304,01Red\x03 \x02bold\x02 \u202Eback\u200B ${'😀' * 5000}',
      metadata: {'display-name': 'A'},
    );
    expect(detailOf(target), startsWith('#a · Red bold back 😀😀😀'));
    expect(detailOf(target).length, lessThan(320));
    expect(detailOf(target), endsWith('😀'));
  });

  test('a call room is known by its prefix', () {
    expect(roomKindOf(sampleTarget('#obby')), isNull);
    expect(roomKindOf(sampleTarget('^lounge')), VoiceRoomKind.publish);
    expect(roomKindOf(sampleTarget(r'$stage')), VoiceRoomKind.stream);
  });

  test('presence stays unknown until the server says something', () {
    expect(presenceOf(null, null), isNull);
    expect(presenceOf(_person(), null), Presence.online);
    expect(presenceOf(_person(away: ''), null), Presence.away);
    expect(presenceOf(null, _watched(online: true)), Presence.online);
    expect(
      presenceOf(_person(away: 'Lunch'), _watched(online: false)),
      Presence.offline,
    );
  });
}
