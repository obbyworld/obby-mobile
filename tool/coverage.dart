import 'dart:io';

void main(List<String> arguments) {
  final minimum = double.parse(arguments.single);
  final covered = <String, bool>{};
  var file = '';
  for (final line in File('coverage/lcov.info').readAsLinesSync()) {
    if (line.startsWith('SF:')) file = line.substring(3);
    if (!line.startsWith('DA:') || _isGenerated(file)) continue;
    final [number, hits, ...] = line.substring(3).split(',');
    covered.update(
      '$file:$number',
      (wasHit) => wasHit || hits != '0',
      ifAbsent: () => hits != '0',
    );
  }
  if (covered.isEmpty) {
    stderr.writeln('No covered lines found.');
    exit(2);
  }
  final percent =
      100 * covered.values.where((hit) => hit).length / covered.length;
  stdout.writeln('Coverage ${percent.toStringAsFixed(1)}%, floor $minimum%');
  if (percent < minimum) exit(1);
}

bool _isGenerated(String path) =>
    path.endsWith('.g.dart') || path.contains('lib/l10n/');
