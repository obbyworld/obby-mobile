import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';

/// Who of a channel a mask hits. It is not sure where somebody could be hit by
/// what we do not know of them.
typedef MaskReach = ({List<String> hits, bool isSure});

/// Only the server can read a mask such as `~account:ada` or `m:ada!*@*`.
final _special = RegExp(
  r'^[~$]|^[a-z]+:.*[^0-9a-f:.*?/]',
  caseSensitive: false,
);

/// The whole of what the reader typed. Servers complete it in ways of their
/// own, so we do it before we say whom it hits.
String wholeMask(String typed) =>
    switch ((typed.contains('!'), typed.contains('@'))) {
      _ when _special.hasMatch(typed) => typed,
      (true, true) => typed,
      (true, false) => '$typed@*',
      (false, true) => '*!$typed',
      // No nick has these, and every address does.
      _ when typed.contains(RegExp('[.:]')) => '*!*@$typed',
      _ => '$typed!*@*',
    };

/// Null for a mask that only the server can read. [matches] is how the server
/// compares a mask.
MaskReach? reachOf(
  String mask,
  List<Member> members,
  bool Function(String mask, String nick, {String? username, String? host})
  matches,
) {
  if (_special.hasMatch(mask)) return null;
  final hits = <String>[];
  var isSure = true;
  for (final Member(person: Person(:nick, :username, :host)) in members) {
    if (matches(mask, nick, username: username, host: host)) {
      hits.add(nick);
    } else if ((username == null || host == null) && !mask.endsWith('!*@*')) {
      isSure = false;
    }
  }
  return (hits: hits, isSure: isSure);
}

/// Whether [name] stands for one alone, and for no mask and no list.
bool isExact(String name) => !name.contains(RegExp(r'[\s*?!@,:]'));

/// Whom a ban hits: whoever has this nick, address or account.
enum Reach { nick, account, address }

/// Every way to name somebody in a ban. What they are not known by is null.
Map<Reach, String> masksOf(
  String nick, {
  required String? account,
  required String? host,
  required ExtendedBans bans,
}) => {
  .nick: '$nick!*@*',
  if ((account, bans.account) case (final name?, final prefix?)
      when isExact(name))
    .account: '$prefix$name',
  if (host != null && isExact(host.replaceAll(':', ''))) .address: '*!*@$host',
};

/// Whom a mask on a list means, the other way round of [masksOf]. Null when it
/// is of a kind that we do not know, or has a pattern in it.
({Reach reach, String who})? readMask(String mask, ExtendedBans bans) {
  if (bans.account case final prefix? when mask.startsWith(prefix)) {
    final who = mask.substring(prefix.length);
    // ObbyIRCd takes 0 for everybody without an account.
    return who != '0' && isExact(who) ? (reach: .account, who: who) : null;
  }
  final parts = RegExp(r'^([^!]+)!\*@(.+)$').firstMatch(mask);
  return switch ((parts?[1], parts?[2])) {
    ('*', final who?) when isExact(who.replaceAll(':', '')) => (
      reach: .address,
      who: who,
    ),
    (final who?, '*') when isExact(who) => (reach: .nick, who: who),
    _ => null,
  };
}

/// Takes apart what [spellBan] puts together.
({String mask, bool isSilence, int? minutes}) readBan(
  String spelled,
  ExtendedBans bans,
) {
  final timed = switch (bans.timed) {
    final prefix? => RegExp(
      '^${RegExp.escape(prefix)}(\\d+):',
    ).firstMatch(spelled),
    null => null,
  };
  final rest = spelled.substring(timed?.end ?? 0);
  final silence = bans.mute;
  final isSilence = silence != null && rest.startsWith(silence);
  return (
    mask: isSilence ? rest.substring(silence.length) : rest,
    isSilence: isSilence,
    minutes: int.tryParse(timed?[1] ?? ''),
  );
}

String spellBan(
  String mask,
  ExtendedBans bans, {
  required bool isSilence,
  required int? minutes,
}) => [
  if (minutes != null) '${bans.timed}$minutes:',
  if (isSilence) ?bans.mute,
  mask,
].join();

/// A few of [nicks] to read out, and how many more there are.
(String names, int more) firstNames(List<String> nicks) => (
  nicks.take(3).map(shownName).join(', '),
  nicks.length > 3 ? nicks.length - 3 : 0,
);
