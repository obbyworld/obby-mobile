/// Matches [names], folded as the server compares them, where they stand alone.
RegExp? mentionPattern(
  Iterable<String> names,
  String Function(String text) fold,
) {
  final folded = [
    for (final name in names)
      if (name.trim().isNotEmpty) RegExp.escape(fold(name.trim())),
  ]..sort((a, b) => b.length.compareTo(a.length));
  if (folded.isEmpty) return null;
  const nick = r'[\p{L}\p{N}_\[\]\\`^{}|-]';
  return RegExp('(?<!$nick)(?:${folded.join('|')})(?!$nick)', unicode: true);
}
