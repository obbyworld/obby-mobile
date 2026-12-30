import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _allowedImports = {
  'app': {'app', 'features', 'engine', 'data', 'ui', 'l10n'},
  'features': {'features', 'engine', 'data', 'ui', 'l10n'},
  'engine': {'engine'},
  'data': {'data'},
  'ui': {'ui', 'l10n'},
};

/// Names that reach the network or another app, and their only home.
final _guarded = {
  RegExp(
    r'\b(HttpClient|NetworkImage|Image\.network|FadeInImage\.\w*[nN]etwork\w*)\b',
  ): 'lib/data/net/',
  RegExp('package:(http|dio|cached_network_image)/'): 'lib/data/net/',
  RegExp(r'\b(Socket|SecureSocket|RawSocket|WebSocket)\.\w*[cC]onnect'):
      'lib/engine/transport/',
  RegExp('package:url_launcher/'): 'lib/data/links/',
  RegExp('package:obby_client/obby_client'): 'lib/engine/',
};

void main() {
  final sources = {
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'))
            .where((file) => !file.path.startsWith('lib/l10n/')))
      file.path: file.readAsStringSync(),
  };

  test('layers import only what they may', () {
    final broken = <String>[];
    for (final MapEntry(key: path, value: source) in sources.entries) {
      final [_, layer, ...rest] = path.split('/');
      final allowed = _allowedImports[layer];
      if (allowed == null) continue;
      for (final target in _projectImports(source)) {
        final [targetLayer, ...targetRest] = target.split('/');
        final otherFeature =
            layer == 'features' &&
            targetLayer == 'features' &&
            targetRest.first != rest.first;
        if (!allowed.contains(targetLayer) || otherFeature) {
          broken.add('$path imports $target');
        }
      }
    }
    expect(broken, isEmpty);
  });

  test('project files are imported by package name', () {
    final relative = [
      for (final MapEntry(key: path, value: source) in sources.entries)
        if (RegExp(
          '^import [\'"](?!package:|dart:)',
          multiLine: true,
        ).hasMatch(source))
          path,
    ];
    expect(relative, isEmpty);
  });

  test('network and link access stays in its own folder', () {
    final broken = [
      for (final MapEntry(key: path, value: source) in sources.entries)
        for (final MapEntry(key: name, value: home) in _guarded.entries)
          if (!path.startsWith(home) && name.hasMatch(source))
            '$path uses ${name.firstMatch(source)![0]}',
    ];
    expect(broken, isEmpty);
  });
}

Iterable<String> _projectImports(String source) => RegExp(
  '''^import ['"]package:obby_mobile/([^'"]+)['"]''',
  multiLine: true,
).allMatches(source).map((match) => match[1]!);
