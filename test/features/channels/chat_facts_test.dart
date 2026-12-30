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

  test('formatting codes and direction marks are gone, long text is cut', () {
    final target = sampleTarget(
      '#a',
      topic: '\x0304,01Red\x03 \x02bold\x02 \u202Eback ${'x' * 5000}',
      metadata: {'display-name': '\u202EA\nB'},
    );
    expect(titleOf(target), 'AB');
    expect(detailOf(target), startsWith('#a · Red bold back xxx'));
    expect(detailOf(target).length, lessThan(320));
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
