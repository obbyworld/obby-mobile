@Tags(['golden'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';

import '../../tool/leak_chat/canary.dart';
import '../engine/engine_fixture.dart';
import 'golden_app.dart';

const List<(String, String, int?, int?)> _publicServers = [
  (
    'Juniper',
    'Open source projects and the people who write them',
    28410,
    21050,
  ),
  ('Marsh', 'Friends since 1996', 1903, 640),
  ('Pebble', '', 214, 88),
  (
    'Lantern',
    'A quiet place for books, poems and long evenings with a cup of '
        'tea and a story that never seems to end',
    72,
    null,
  ),
  ('Orbit', 'Space, radio and electronics', null, null),
  ('Thicket', 'Games', 5120, 1311),
  ('Quarry', 'Music and tracker files', 377, 120),
  ('Saffron', 'Cooking in many languages', 95, 41),
];

void main() {
  setUpAll(loadFonts);
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  late Canary canary;
  setUp(() async {
    canary = await Canary.start()
      ..answer = (request) => request.response.write(
        jsonEncode([
          for (final (name, description, users, channels) in _publicServers)
            {
              'name': name,
              'description': description,
              'ircs': 'ircs://irc.${name.toLowerCase()}.example:6697',
              'users': users,
              'channels': channels,
            },
        ]),
      );
  });
  tearDown(() => canary.stop());

  /// The list comes over a real socket, and the app that asks for it lives in
  /// the time of the test, so we let both go on in turn.
  Future<void> refresh(WidgetTester tester) async {
    final app = tester.state<ObbyAppState>(find.byType(ObbyApp));
    final servers = app.startup!.publicServers;
    unawaited(servers.refresh());
    for (var round = 0; servers.isLoading && round < 400; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(servers.isLoading, isFalse);
  }

  Future<void> openHome(WidgetTester tester) async {
    await refresh(tester);
    await tester.tap(find.byTooltip('Home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  for (final (name, size, brightness, textScale) in [
    ('phone', const Size(360, 800), Brightness.dark, 1.0),
    ('landscape', const Size(800, 360), Brightness.dark, 1.0),
    ('tablet', const Size(1180, 820), Brightness.light, 1.0),
    ('large_text', const Size(320, 800), Brightness.light, 2.0),
  ]) {
    testWidgets('with the public servers, $name', (tester) async {
      await compare(
        tester,
        await phone(tester),
        'home_$name',
        size: size,
        brightness: brightness,
        textScale: textScale,
        network: canary.network,
        before: () => openHome(tester),
      );
    });

    testWidgets('a picked server, $name', (tester) async {
      await compare(
        tester,
        await phone(tester),
        'home_picked_$name',
        size: size,
        brightness: brightness,
        textScale: textScale,
        network: canary.network,
        before: () async {
          await openHome(tester);
          await tap(tester, find.text('Juniper'));
          await tap(tester, find.text('Login to an account'));
        },
      );
    });
  }

  for (final (name, size, brightness) in [
    ('phone', const Size(360, 800), Brightness.dark),
    ('tablet', const Size(1180, 820), Brightness.light),
  ]) {
    testWidgets('a server by hand, $name', (tester) async {
      await compare(
        tester,
        await phone(tester),
        'home_by_hand_$name',
        size: size,
        brightness: brightness,
        network: canary.network,
        before: () async {
          await openHome(tester);
          await tester.tap(find.byTooltip('Add Server'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
    });
  }

  testWidgets('a newer list that did not come', (tester) async {
    await compare(
      tester,
      await phone(tester),
      'home_offline',
      network: canary.network,
      before: () async {
        await openHome(tester);
        canary.answer = (request) => request.response.statusCode = 500;
        await refresh(tester);
        await tester.pump();
      },
    );
  });
}
