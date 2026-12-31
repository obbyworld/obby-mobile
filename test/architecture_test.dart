import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _allowedImports = {
  'app': {'app', 'features', 'engine', 'data', 'ui', 'l10n'},
  'features': {'features', 'engine', 'data', 'ui', 'l10n'},
  'engine': {'engine', 'data'},
  'data': {'data'},
  'ui': {'ui', 'l10n'},
};

typedef _Guard = ({RegExp name, List<String> homes, String example});

const _gate = 'lib/data/net/';
const _gateNetwork = 'lib/data/net/gate_network.dart';
const _transport = 'lib/engine/transport/';
const _secret = 'data/secrets/secret.dart';

/// Names that reach the network, another app or a log, and their only homes.
final _guarded = <_Guard>[
  (
    name: RegExp(
      r'\b(HttpClient|HttpServer|NetworkImage|NetworkAssetBundle)\b',
    ),
    homes: [_gate],
    example: 'HttpClient()',
  ),
  (
    name: RegExp(r'\.(\w*[nN]etwork|networkUrl|fromUrl|setUrl)\('),
    homes: [],
    example: "Image.network('x')",
  ),
  (
    name: RegExp(r'\bUrlSource\('),
    homes: [],
    example: "player.play(UrlSource('x'))",
  ),
  (
    name: RegExp(r'\bAudioSource\.uri\('),
    homes: [],
    example: 'AudioSource.uri(uri)',
  ),
  (
    name: RegExp(r'''\bMedia\(\s*['"]http'''),
    homes: [],
    example: "Media('https://example.org')",
  ),
  (
    name: RegExp('package:(html|http|dio|web_socket_channel|web_socket)/'),
    homes: [],
    example: "import 'package:http/http.dart';",
  ),
  (
    name: RegExp(r'\b(Raw|Secure|RawSecure|RawDatagram|Web)?Socket\.\w'),
    homes: [_transport, _gateNetwork],
    example: 'RawDatagramSocket.bind',
  ),
  (
    name: RegExp(r'\b(onBadCertificate|badCertificateCallback)\b'),
    homes: ['lib/engine/transport/link.dart'],
    example: 'client.badCertificateCallback = accept',
  ),
  (
    name: RegExp(r'\bInternetAddress\.lookup\b'),
    homes: [_transport, _gateNetwork],
    example: 'InternetAddress.lookup',
  ),
  (
    name: RegExp(r'\b(HttpOverrides|IOOverrides)\b'),
    homes: ['lib/data/net/network_guard.dart'],
    example: 'HttpOverrides.global = null',
  ),
  (
    name: RegExp(r'\bcontactUri\b'),
    homes: ['lib/data/'],
    example: 'link.contactUri',
  ),
  (
    name: RegExp('package:record/'),
    homes: ['lib/data/media/voice_recording.dart'],
    example: "import 'package:record/record.dart';",
  ),
  (
    name: RegExp('package:(gal|share_plus)/'),
    homes: ['lib/data/media/hand_over.dart'],
    example: "import 'package:gal/gal.dart';",
  ),
  (
    name: RegExp('package:video_player/'),
    homes: [
      'lib/features/media/player/',
      'lib/features/chat/composer/sound_preview.dart',
    ],
    example: "import 'package:video_player/video_player.dart';",
  ),
  (
    name: RegExp(r'\bVideoPlayerController\.(?!file\()'),
    homes: [],
    example: 'VideoPlayerController.networkUrl(uri)',
  ),
  (
    name: RegExp(r'\bwrite\s*\.clear(Chat|Everything|Server)\b'),
    homes: ['lib/data/servers.dart', 'lib/engine/connections.dart'],
    example: 'store.write.clearChat(chat)',
  ),
  (
    name: RegExp(r'package:url_launcher|\blaunchUrl(String)?\b'),
    homes: ['lib/data/links/open_link.dart'],
    example: 'launchUrl(uri)',
  ),
  (
    name: RegExp('package:flutter_web_auth_2'),
    homes: ['lib/data/net/sign_in.dart'],
    example: "import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';",
  ),
  (
    name: RegExp('package:(webview_flutter|flutter_inappwebview)'),
    homes: [],
    example: "import 'package:webview_flutter/webview_flutter.dart';",
  ),
  (
    name: RegExp(r'\.reveal\b'),
    homes: ['lib/data/secrets/', _transport, 'lib/data/net/file_host.dart'],
    example: 'secret.reveal()',
  ),
  (
    name: RegExp(r'\b(stun|turn)s?:\S', caseSensitive: false),
    homes: [],
    example: "'stun:stun.example.org'",
  ),
  (
    name: RegExp(r'\b(print|debugPrint|debugPrintStack)\(|dart:developer'),
    homes: [],
    example: 'debugPrint(line)',
  ),
  (
    name: RegExp('package:obby_client/obby_client'),
    homes: ['lib/engine/', 'lib/data/net/gate.dart'],
    example: "import 'package:obby_client/obby_client.dart';",
  ),
];

/// Packages that render HTML, load by themselves or report to someone.
final _bannedPackages = RegExp(
  '^  (flutter_html|flutter_widget_from_html.*|flutter_markdown.*|'
  'markdown_widget|gpt_markdown|google_fonts|cached_network_image.*|'
  'firebase_analytics.*|firebase_crashlytics.*|sentry.*|posthog.*|'
  'amplitude.*|mixpanel.*|datadog.*|bugsnag.*):',
  multiLine: true,
);

/// Code that runs in an isolate of its own, where no guard is up yet.
final _isolateStart = RegExp(
  r'\bIsolate\.(run|spawn|spawnUri)\b|\bcompute\b|vm:entry-point|\bmain\(',
);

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
        if (target == _secret && path.startsWith(_transport)) continue;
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

  test('network, link and log access stays in its own place', () {
    final broken = [
      for (final MapEntry(key: path, value: source) in sources.entries)
        for (final (:name, :homes, example: _) in _guarded)
          if (!homes.any(path.startsWith) && name.hasMatch(source))
            '$path uses ${name.firstMatch(source)![0]}',
    ];
    expect(broken, isEmpty);
  });

  test('each guard catches what it is for', () {
    for (final (:name, homes: _, :example) in _guarded) {
      expect(name.hasMatch(example), isTrue, reason: example);
    }
    expect(_bannedPackages.hasMatch('packages:\n  google_fonts:\n'), isTrue);
    for (final start in [
      'Isolate.run(work)',
      'compute<int, int>(work, 1)',
      'Future<void> main() async {',
      'main() => run();',
    ]) {
      expect(_isolateStart.hasMatch(start), isTrue, reason: start);
    }
  });

  test('every isolate puts the network guard up', () {
    final unguarded = [
      for (final MapEntry(key: path, value: source) in sources.entries)
        if (_isolateStart.hasMatch(source) &&
            !source.contains('installNetworkGuard'))
          path,
    ];
    expect(unguarded, isEmpty);
  });

  test('the app listens on every channel that the phone code uses', () {
    final name = RegExp(r'world\.obby\.mobile/(\w+)');
    Set<String> namesIn(String source) => {
      for (final match in name.allMatches(source)) match[1]!,
    };
    final known = namesIn(sources.values.join('\n'));
    for (final folder in ['ios/Runner', 'android/app/src/main/kotlin']) {
      final used = {
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File && RegExp(r'\.(swift|kt)$').hasMatch(file.path))
            ...namesIn(file.readAsStringSync()),
      };
      expect(used, isNotEmpty);
      expect(used.difference(known), isEmpty, reason: folder);
    }
  });

  test('no package renders html, loads by itself or reports to someone', () {
    final banned = _bannedPackages
        .allMatches(File('pubspec.lock').readAsStringSync())
        .map((match) => match[1]);
    expect(banned, isEmpty);
  });
}

Iterable<String> _projectImports(String source) => RegExp(
  '''^import ['"]package:obby_mobile/([^'"]+)['"]''',
  multiLine: true,
).allMatches(source).map((match) => match[1]!);
