import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/features/members/rights.dart';

import 'people.dart';

const _unreal = {
  'PREFIX': '(qaohv)~&@%+',
  'EXTBAN': '~,acfijmnpqrtACFGMOST',
  'ACCOUNTEXTBAN': 'account,a',
};
const _ergo = {'PREFIX': '(qaohv)~&@%+', 'EXTBAN': ',m'};

void main() {
  Rights rights(
    String ours,
    String theirs, {
    Map<String, String?> isupport = _unreal,
    String me = 'me',
    String nick = 'them',
  }) => Rights.of(
    [member(person(me), ours), member(person(nick), theirs)],
    me: me.toUpperCase(),
    nick: nick,
    isupport: isupport,
    fold: (nick) => nick.toLowerCase(),
  );

  test('acts only on whom every server lets us act on', () {
    const marks = ['~', '&', '@', '%', '+', ''];
    expect(
      {
        for (final ours in marks)
          ours: [
            for (final theirs in marks)
              if (rights(ours, theirs).canKick) theirs,
          ].join(' '),
      },
      {
        '~': '~ & @ % + ',
        '&': '@ % + ',
        '@': '@ % + ',
        '%': '+ ',
        '+': '',
        '': '',
      },
    );
    expect(rights('+@', '+').canKick, isTrue);
    expect(rights('@', '+~').canKick, isFalse);
  });

  test('gives only the ranks below ours', () {
    String ranks(String ours) =>
        rights(ours, '').ranks.map((rank) => rank.mode).join();
    expect(
      [
        for (final ours in ['~', '&', '@', '%', '+']) ranks(ours),
      ],
      ['qaohv', 'ohv', 'ohv', 'v', ''],
    );
  });

  test('a halfop bans only where the server lets them', () {
    final onUnreal = rights('%', '');
    expect((onUnreal.canBan, onUnreal.canSilence), (true, true));
    final onErgo = rights('%', '', isupport: _ergo);
    expect((onErgo.canKick, onErgo.canBan), (true, false));
    expect(onErgo.canSilence, isFalse);
  });

  test('does nothing to ourselves, a stranger or a mask', () {
    final all = [member(person('me'), '~'), member(person('a*'))];
    for (final nick in ['me', 'gone', 'a*']) {
      final rights = Rights.of(
        all,
        me: 'me',
        nick: nick,
        isupport: _unreal,
        fold: (nick) => nick,
      );
      expect((rights.canKick, rights.canBan), (false, false), reason: nick);
      expect(rights.ranks, isEmpty);
    }
  });

  test('names a person in a ban and nobody else', () {
    Map<Reach, String> masks({
      String host = 'ada.example.org',
      Map<String, String?> isupport = _unreal,
    }) => masksOf('ada', account: 'ada_l', host: host, isupport: isupport);
    expect(masks(), {
      Reach.nick: 'ada!*@*',
      Reach.account: '~account:ada_l',
      Reach.address: '*!*@ada.example.org',
    });
    expect(masks(isupport: _ergo).keys, [Reach.nick, Reach.address]);
    expect(masks(host: '*'), isNot(contains(Reach.address)));
    expect(masks(host: 'a b'), isNot(contains(Reach.address)));
    expect(masks(host: '2001:db8::1'), contains(Reach.address));
  });

  test('reads a mask back, and claims nothing of what it does not know', () {
    ({Reach reach, String who})? read(String mask) => readMask(mask, _unreal);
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
    expect(BanKinds.of(_unreal).read('~time:60:~quiet:ada!*@*'), (
      mask: 'ada!*@*',
      isSilence: true,
      minutes: 60,
    ));
    expect(BanKinds.of(_ergo).read('m:ada!*@*').isSilence, isTrue);
  });

  test('spells a ban as the server knows it', () {
    String? spell(Map<String, String?> isupport, {int? minutes}) =>
        switch (BanKinds.of(isupport)) {
          BanKinds(silence: null) => null,
          final kinds => kinds.spell(
            'ada!*@*',
            isSilence: true,
            minutes: minutes,
          ),
        };
    expect(spell(_unreal, minutes: 60), '~time:60:~quiet:ada!*@*');
    expect(spell(_ergo), 'm:ada!*@*');
    expect(BanKinds.of(_ergo).isTimed, isFalse);
    // An older server knows them by their letters alone.
    expect(spell({'EXTBAN': '~,qt'}), isNull);
    expect(spell({}), isNull);
  });
}
