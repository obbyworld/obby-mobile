import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/members/member_groups.dart';

import 'people.dart';

void main() {
  Map<String, List<String>> groups(
    List<Member> members, {
    String? prefixes = '(qaohv)~&@%+',
    String query = '',
  }) => {
    for (final (:rank, :members) in groupsOf(
      members,
      prefixes: prefixes,
      query: query,
    ))
      rank: [for (final member in members) member.person.nick],
  };

  test('everybody stands under their highest rank, highest first', () {
    final found = groups(somePeople);
    expect(found.keys, ['q', 'o', 'h', 'v', '']);
    expect(found['q'], ['dj']);
    expect(found['v'], ['Greta', 'maya']);
  });

  test('finds a nick, a display name and a real name in any case', () {
    expect(groups(somePeople, query: ' GRET').values, [
      ['Greta'],
    ]);
    expect(groups(somePeople, query: 'freifrau'), {
      '': ['bookworm'],
    });
    expect(groups(somePeople, query: 'recipe'), {
      'h': ['teabot'],
    });
    expect(groups(somePeople, query: 'nobody'), isEmpty);
  });

  test('a server can have other ranks, or name them badly', () {
    final members = [member(person('ann'), '!'), member(person('bo'), '@')];
    expect(groups(members, prefixes: '(Yo)!@').keys, ['Y', 'o']);
    expect(groups(members, prefixes: null).keys, ['o', '!']);
    expect(groups(members, prefixes: '(o)!@').keys, ['o', '@']);
    expect(groups(members, prefixes: '').keys, ['!', '@']);
  });
}
