import 'package:obby_client/types.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Some members of a channel under one rank: the letter of its mode, the prefix
/// when the server does not name the mode, or nothing.
typedef MemberGroup = ({String rank, List<Member> members});

final _ranks = RegExp(r'^\((.*)\)(.*)$');

/// Those who match [query] by their highest rank, in the order they came in.
/// [prefixes] is what the server says of its ranks, as in `(ov)@+`.
List<MemberGroup> groupsOf(
  List<Member> members, {
  required String? prefixes,
  String query = '',
}) {
  final known = _ranks.firstMatch(prefixes ?? '(ov)@+');
  final modes = (known?[1] ?? '').split('');
  final names = {
    for (final (index, mark) in (known?[2] ?? '').split('').indexed)
      mark: modes.elementAtOrNull(index) ?? mark,
  };
  final groups = {
    for (final mark in names.keys) mark: <Member>[],
    '': <Member>[],
  };
  final wanted = query.trim().toLowerCase();
  for (final member in members) {
    if (!_matches(member.person, wanted)) continue;
    final mark = member.prefixes.isEmpty ? '' : member.prefixes[0];
    (groups[mark] ??= []).add(member);
  }
  return [
    for (final MapEntry(key: mark, value: members) in groups.entries)
      if (members.isNotEmpty) (rank: names[mark] ?? mark, members: members),
  ];
}

bool _matches(Person person, String wanted) =>
    wanted.isEmpty ||
    [
      person.nick,
      person.metadata['display-name'],
      person.realname,
    ].any((name) => name != null && name.toLowerCase().contains(wanted));

/// What a [rank] is called, by the letter of its mode.
String rankName(String rank, L10n l10n) => switch (rank) {
  '' => l10n.membersTitle,
  'q' => l10n.membersOwner,
  'a' => l10n.membersAdmin,
  'o' => l10n.membersOp,
  'h' => l10n.membersHalfop,
  'v' => l10n.membersVoice,
  // A server can have ranks of its own.
  _ => rank,
};
