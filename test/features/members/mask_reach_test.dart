import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/features/members/channel_settings/mask_reach.dart';

import 'moderation_fixture.dart';
import 'people.dart';

const _ergoBans = ExtendedBans(mute: 'm:');

void main() {
  test('masks are completed as servers do', () {
    expect(wholeMask('ada'), 'ada!*@*');
    expect(wholeMask('*@host'), '*!*@host');
    expect(wholeMask('ada!u'), 'ada!u@*');
    expect(wholeMask('10.0.0.*'), '*!*@10.0.0.*');
    expect(wholeMask('2001:db8::1'), '*!*@2001:db8::1');
    expect(wholeMask('~account:ada'), '~account:ada');
    expect(wholeMask('m:ada!*@*'), 'm:ada!*@*');
  });

  test('knows whom a mask hits, and when that is not sure', () {
    MaskReach? reach(String mask, List<Member> members) =>
        reachOf(mask, members, ObbyClient.matchesMask);
    expect(reach('m:ada!*@*', teaRoom), null);
    expect(reach('A?A!*@*', teaRoom)!.hits, ['ada']);
    final unknown = [
      member(Person.fromJson({'nick': 'eve'})),
    ];
    expect(reach('*!*@bad.example', unknown)!.isSure, false);
    expect(reach('zoe!*@*', unknown)!.isSure, true);
  });

  test('names a person in a ban and nobody else', () {
    Map<Reach, String> masks({
      String host = 'ada.example.org',
      ExtendedBans bans = unrealBans,
    }) => masksOf('ada', account: 'ada_l', host: host, bans: bans);
    expect(masks(), {
      Reach.nick: 'ada!*@*',
      Reach.account: '~account:ada_l',
      Reach.address: '*!*@ada.example.org',
    });
    expect(masks(bans: _ergoBans).keys, [Reach.nick, Reach.address]);
    expect(masks(host: '*'), isNot(contains(Reach.address)));
    expect(masks(host: 'a b'), isNot(contains(Reach.address)));
    expect(masks(host: '2001:db8::1'), contains(Reach.address));
  });

  test('reads a mask back, and claims nothing of what it does not know', () {
    ({Reach reach, String who})? read(String mask) =>
        readMask(mask, unrealBans);
    expect(read('ada!*@*'), (reach: Reach.nick, who: 'ada'));
    expect(read('*!*@10.0.0.1'), (reach: Reach.address, who: '10.0.0.1'));
    expect(read('*!*@2001:db8::1'), (reach: Reach.address, who: '2001:db8::1'));
    expect(read('~account:ada'), (reach: Reach.account, who: 'ada'));
    for (final mask in [
      '~account:0',
      '~account:*',
      'a*!*@*',
      '*!*@*',
      '*!*@*.example.org',
      '*!root@example.org',
      '~country:DE',
      '~quiet:ada!*@*',
    ]) {
      expect(read(mask), isNull, reason: mask);
    }
  });

  test('a ban is spelled and read as the server knows it', () {
    for (final (bans, minutes, spelled) in [
      (unrealBans, 60, '~time:60:~quiet:ada!*@*'),
      (unrealBans, null, '~quiet:ada!*@*'),
      (_ergoBans, null, 'm:ada!*@*'),
    ]) {
      expect(
        spellBan('ada!*@*', bans, isSilence: true, minutes: minutes),
        spelled,
      );
      expect(readBan(spelled, bans), (
        mask: 'ada!*@*',
        isSilence: true,
        minutes: minutes,
      ));
    }
    expect(readBan('m:ada!*@*', unrealBans).isSilence, isFalse);
  });
}
