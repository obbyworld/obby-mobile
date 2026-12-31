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

/// Null for a mask that only the server can read.
MaskReach? reachOf(String mask, List<Member> members) {
  if (_special.hasMatch(mask)) return null;
  final pattern = RegExp(
    '^${RegExp.escape(mask).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$',
    caseSensitive: false,
  );
  final hits = <String>[];
  var isSure = true;
  for (final Member(person: Person(:nick, :username, :host)) in members) {
    if (pattern.hasMatch('$nick!${username ?? ''}@${host ?? ''}')) {
      hits.add(nick);
    } else if ((username == null || host == null) && !mask.endsWith('!*@*')) {
      isSure = false;
    }
  }
  return (hits: hits, isSure: isSure);
}

/// A few of [nicks] to read out, and how many more there are.
(String names, int more) firstNames(List<String> nicks) => (
  nicks.take(3).map(shownName).join(', '),
  nicks.length > 3 ? nicks.length - 3 : 0,
);
