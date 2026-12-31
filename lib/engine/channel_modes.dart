import 'package:obby_client/types.dart';

/// The modes of a channel that this server has. Without `draft/named-modes` it
/// tells only their letters, and we name those that mean the same everywhere.
List<NamedMode> modesOf(ClientState state) {
  if (state.offeredModes.isNotEmpty) return state.offeredModes;
  final isupport = state.isupport;
  String letterOf(String token, String usual) => switch (isupport[token]) {
    null || '' => usual,
    final letter => letter,
  };
  final names = {
    'b': 'ban',
    letterOf('EXCEPTS', 'e'): 'banex',
    letterOf('INVEX', 'I'): 'invex',
    'i': 'inviteonly',
    'k': 'key',
    'l': 'limit',
    'm': 'moderated',
    'n': 'noextmsg',
    'p': 'private',
    's': 'secret',
    't': 'topiclock',
  };
  final groups = (isupport['CHANMODES'] ?? 'b,k,l,imnpst').split(',');
  return [
    for (final (index, kind) in const [
      NamedModeKind.list,
      NamedModeKind.parameter,
      NamedModeKind.parameterWhenSet,
      NamedModeKind.flag,
    ].indexed)
      for (final letter in (groups.elementAtOrNull(index) ?? '').split(''))
        if (letter.isNotEmpty)
          NamedMode(name: names[letter] ?? letter, kind: kind, letter: letter),
  ];
}

extension ModeText on NamedMode {
  /// What a channel with these modes has for this one: `on` for a switch, a
  /// star for a value that the server hides, and nothing when it is not set.
  String textIn(Map<String, String?> modes, Map<String, String?> namedModes) {
    final all = letter == null ? namedModes : modes;
    final key = letter ?? name;
    if (!all.containsKey(key)) return '';
    return kind == .flag ? 'on' : all[key] ?? '*';
  }
}
