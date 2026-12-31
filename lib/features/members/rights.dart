import 'package:obby_client/types.dart';

final _ranks = RegExp(r'^\((.*)\)(.*)$');

/// The letter of the mode that gives a rank, or its mark when the server does
/// not name the mode.
typedef Rank = ({String mode, String mark});

/// The ranks of a server, the highest first. [prefixes] is what it says of
/// them, as in `(ov)@+`.
List<Rank> ranksOf(String? prefixes) {
  final known = _ranks.firstMatch(prefixes ?? '(ov)@+');
  final modes = (known?[1] ?? '').split('');
  return [
    for (final (index, mark) in (known?[2] ?? '').split('').indexed)
      (mode: modes.elementAtOrNull(index) ?? mark, mark: mark),
  ];
}

/// Whether somebody of the rank [ours] may act on one of the rank [theirs], and
/// give and take that rank. Servers differ in the rest, so this is only what
/// UnrealIRCd, ObbyIRCd and Ergo have in common. Null is no rank.
bool hasPowerOver(String? ours, String? theirs) => switch (theirs) {
  null || 'v' => const {'q', 'a', 'o', 'h'}.contains(ours),
  'h' || 'o' => const {'q', 'a', 'o'}.contains(ours),
  'a' || 'q' => ours == 'q',
  _ => false,
};

/// What we may do with one person in one channel.
final class Rights {
  const new _({
    required this.canKick,
    required this.canBan,
    required this.canSilence,
    required this.ranks,
  });

  factory of(
    List<Member> members, {
    required String me,
    required String nick,
    required Map<String, String?> isupport,
    required CaseFolded Function(String nick) fold,
  }) {
    final them = memberIn(members, nick, fold);
    final known = ranksOf(isupport['PREFIX']);
    String? rankOf(Member? member) => known
        .where((rank) => member?.prefixes.contains(rank.mark) ?? false)
        .firstOrNull
        ?.mode;
    final ours = rankOf(memberIn(members, me, fold));
    final mayAct =
        them != null &&
        fold(nick) != fold(me) &&
        _isExact(nick) &&
        hasPowerOver(ours, rankOf(them));
    final bans = BanKinds.of(isupport);
    // Ergo lets a halfop kick and not ban.
    final mayBan = mayAct && (ours != 'h' || bans.isTimed);
    return Rights._(
      canKick: mayAct,
      canBan: mayBan,
      canSilence: mayBan && bans.silence != null,
      ranks: [
        if (mayAct)
          for (final rank in known)
            if (hasPowerOver(ours, rank.mode)) rank,
      ],
    );
  }

  final bool canKick;
  final bool canBan;
  final bool canSilence;

  /// Those that we may give and take.
  final List<Rank> ranks;
}

/// Whether [me] runs this channel. Servers differ in what a halfop may change,
/// so we offer it and show what is refused.
bool runsChannel(
  List<Member> members,
  String me, {
  required Map<String, String?> isupport,
  required CaseFolded Function(String nick) fold,
}) {
  final marks = memberIn(members, me, fold)?.prefixes ?? '';
  return ranksOf(isupport['PREFIX']).any(
    (rank) =>
        const {'q', 'a', 'o', 'h'}.contains(rank.mode) &&
        marks.contains(rank.mark),
  );
}

Member? memberIn(
  List<Member> members,
  String nick,
  CaseFolded Function(String nick) fold,
) {
  for (final member in members) {
    if (member.person.nick == nick) return member;
  }
  final id = fold(nick);
  return members.where((it) => fold(it.person.nick) == id).firstOrNull;
}

/// Whether [name] stands for one alone, and for no mask and no list.
bool _isExact(String name) => !name.contains(RegExp(r'[\s*?!@,:]'));

/// Whom a ban hits: whoever has this nick, address or account.
enum Reach { nick, account, address }

/// Every way to name somebody in a ban. What they are not known by is null.
Map<Reach, String> masksOf(
  String nick, {
  required String? account,
  required String? host,
  required Map<String, String?> isupport,
}) {
  final prefix = isupport['EXTBAN']?.split(',').first;
  final kind = isupport['ACCOUNTEXTBAN']?.split(',').first;
  return {
    Reach.nick: '$nick!*@*',
    if (account != null && _isExact(account) && prefix != null && kind != null)
      Reach.account: '$prefix$kind:$account',
    if (host != null && _isExact(host.replaceAll(':', '')))
      Reach.address: '*!*@$host',
  };
}

/// What a server can do beside keeping somebody out for good. A server that
/// does not know a kind of ban can take it for the name of somebody, and the
/// ban does nothing.
final class BanKinds {
  const new _({required this.isTimed, required this.silence});

  factory of(Map<String, String?> isupport) =>
      switch (isupport['EXTBAN']?.split(',')) {
        // Only UnrealIRCd 6 and ObbyIRCd write the kinds of bans as words.
        ['~', final letters]
            when letters.contains('t') &&
                letters.contains('q') &&
                (isupport['ACCOUNTEXTBAN'] ?? '').startsWith('account') =>
          const BanKinds._(isTimed: true, silence: '~quiet:'),
        ['', final letters] when letters.contains('m') => const BanKinds._(
          isTimed: false,
          silence: 'm:',
        ),
        _ => const BanKinds._(isTimed: false, silence: null),
      };

  /// Whether a ban can end by itself.
  final bool isTimed;

  /// What stands before the mask of somebody who may stay but not write.
  final String? silence;

  String spell(String mask, {required bool isSilence, required int? minutes}) =>
      [
        if (minutes != null) '~time:$minutes:',
        if (isSilence) ?silence,
        mask,
      ].join();
}
