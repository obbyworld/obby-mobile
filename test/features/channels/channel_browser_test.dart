import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/channel_browser.dart';
import 'package:obby_mobile/features/channels/channel_directory.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../app/golden_app.dart';
import '../../engine/connected_session.dart';

const _channels = [
  ListedChannel(name: '#off-topic', users: 1840, topic: 'Anything goes'),
  ListedChannel(
    name: '#garden',
    users: 212,
    topic: '[+nt] Tomatoes, roses and a long talk about the weather this year',
  ),
  ListedChannel(name: '#tea', users: 42, topic: 'Green or black?'),
  ListedChannel(name: '#a-channel-with-a-very-long-name-for-books', users: 9),
  ListedChannel(name: '#موسيقى', users: 7, topic: 'أغاني قديمة وجديدة'),
  ListedChannel(name: '#solo', users: 1, topic: ''),
];

void main() {
  setUpAll(loadFonts);

  testWidgets('only a list that we did not ask for counts as typed', (
    tester,
  ) async {
    late final Session session;
    late final ChannelDirectory directory;
    var typed = 0;
    await tester.runAsync(() async {
      // The server lists its channels when we join one.
      (_, session) = await connectedSession(
        tester,
        onSend: (command) => [
          if (command is CommandJoin)
            const ObbyEventChannelsListed(channels: _channels),
        ],
      );
      directory = ChannelDirectory(session, patience: Duration.zero)
        ..onTyped = (() => typed++)
        ..load();
      await pumpEventQueue();
    });
    expect(directory.failure, isNotNull);
    Future<void> list() => tester.runAsync(() async {
      session.send(const CommandJoin(channel: '#tea'));
      await pumpEventQueue();
    });

    await list();
    expect(directory.channels, hasLength(_channels.length));
    expect(directory.failure, isNull);
    expect(typed, 0);
    await list();
    expect(typed, 1);
    directory.dispose();
  });

  testWidgets('a refused list ends the waiting at once', (tester) async {
    late final ChannelDirectory directory;
    await tester.runAsync(() async {
      final (_, session) = await connectedSession(
        tester,
        onSend: (command) => [
          const ObbyEventChannelListFailed(
            reason: SendFailureRefused(code: '421', text: 'Unknown command'),
          ),
        ],
      );
      directory = ChannelDirectory(session)..load();
      expect(directory.isLoading, isTrue);
      await pumpEventQueue();
    });
    expect(directory.isLoading, isFalse);
    expect(directory.failure, isNotNull);
    directory.dispose();
  });

  Future<void> open(
    WidgetTester tester, {
    List<ListedChannel> channels = _channels,
    Size size = const Size(360, 800),
    Brightness brightness = Brightness.dark,
    double textScale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = size * 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final session = await tester.runAsync(() async {
      final (_, session) = await connectedSession(
        tester,
        isupport: {'ELIST': 'UMNCT'},
        onSend: (command) => [
          if (command is CommandListChannels)
            ObbyEventChannelsListed(channels: channels),
        ],
      );
      return session;
    });
    final directory = ChannelDirectory(session!);
    addTearDown(directory.dispose);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: obbyTheme(brightness),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: SafeArea(
            child: ChannelBrowser(
              directory: directory,
              state: session.state.value,
              isJoined: (channel) => channel == '#garden',
              onOpen: (_) {},
              failureText: (_, _) => '',
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }

  for (final (name, size, brightness, textScale) in [
    ('phone', const Size(360, 800), Brightness.dark, 1.0),
    ('tablet', const Size(1180, 820), Brightness.light, 1.0),
    ('large_text', const Size(320, 800), Brightness.dark, 2.0),
  ]) {
    testWidgets('browser, $name', (tester) async {
      await open(
        tester,
        size: size,
        brightness: brightness,
        textScale: textScale,
      );
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/browser_$name.png'),
      );
    }, tags: 'golden');
  }

  testWidgets('a list of thousands builds only the rows in view', (
    tester,
  ) async {
    await open(
      tester,
      channels: [
        for (var i = 0; i < 10000; i++)
          ListedChannel(name: '#room$i', users: i, topic: 'All about $i'),
      ],
    );
    expect(find.byType(InkWell).evaluate().length, lessThan(60));
  });
}
