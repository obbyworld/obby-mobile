import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/chat/preview_card.dart';
import 'package:obby_mobile/features/chat/reactions_bar.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/message_media.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/player_controls.dart';
import 'package:obby_mobile/features/media/viewer/picture_viewer.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/message_text/open_link_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../tool/demo/fake_players.dart';
import '../../tool/leak_chat/canary.dart';
import '../../tool/leak_chat/leak_chat.dart';
import '../../tool/leak_chat/leak_messages.dart';
import '../../tool/leak_chat/network_watch.dart';
import '../data/net/sample_files.dart';

const _fileHost = 'https://files.example.test';

void main() {
  late Canary canary;
  late Directory folder;
  late Gate gate;
  late NetworkWatch watch;
  late FakePlayers players;
  late MediaPlayer player;
  final opened = <Object?>[];
  var copies = 0;
  var readers = 0;

  setUp(() async {
    canary = await Canary.start();
    folder = await Directory.systemTemp.createTemp('leak');
    gate = Gate(
      cacheDirectory: Directory('${folder.path}/cache'),
      network: canary.network,
    );
    watch = NetworkWatch();
    VideoPlayerPlatform.instance = players = FakePlayers();
    player = MediaPlayer();
    opened.clear();
    copies = 0;
    readers = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copies++;
        return null;
      })
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          opened.add(call.arguments);
          return true;
        },
      );
  });
  tearDown(() async {
    watch.stop();
    // The player of the system never gets an address.
    expect(players.opened.where((it) => !it.isScheme('file')), isEmpty);
    gate.close();
    await canary.stop();
    await folder.delete(recursive: true);
  });

  ValueStore valuesWith(MediaLevel level) {
    final values = ValueStore.open(File('${folder.path}/values.json'));
    values.of(Setting.mediaLevel).value = level;
    values.of(Setting.fileHosts, server: LeakChat.server).value = [_fileHost];
    return values;
  }

  /// Lets files, name lookups and sockets make progress, which a widget test
  /// otherwise holds still.
  Future<void> settle(WidgetTester tester) async {
    for (var round = 0; round < 3; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> hearSomething(WidgetTester tester) async {
    for (var round = 0; canary.requests.isEmpty && round < 100; round++) {
      await settle(tester);
    }
    expect(canary.requests, isNotEmpty);
  }

  Future<void> stopLoading(WidgetTester tester) async {
    gate.close();
    await settle(tester);
    // The loads and connections that were open hold timers of up to a minute.
    await tester.pump(const Duration(minutes: 1));
  }

  Future<void> show(WidgetTester tester, Widget chat) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(body: chat),
      ),
    );
    await settle(tester);
  }

  /// Every link of a message, where a finger would hit it.
  List<Offset> linksIn(WidgetTester tester, Finder message) => [
    for (final element
        in find
            .descendant(of: message, matching: find.byType(RichText))
            .evaluate())
      if (element.renderObject case final RenderParagraph paragraph)
        ..._linksOf(paragraph),
  ];

  /// Does everything a finger can do, and returns how many links asked first.
  Future<int> useChat(WidgetTester tester, List<LeakMessage> messages) async {
    var questions = 0;
    for (final message in messages) {
      final row = find.byKey(ValueKey(message.path));
      await tester.scrollUntilVisible(
        row,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      final text = find.descendant(of: row, matching: find.byType(MessageText));
      final said = find.descendant(
        of: find.descendant(of: row, matching: find.byType(ChatRow)).first,
        matching: find.byWidgetPredicate(
          (it) => it is MessageText || it is MessageMedia,
        ),
      );

      for (final link in linksIn(tester, text)) {
        await tester.tapAt(link);
        await tester.pump(const Duration(milliseconds: 300));
        if (find.byType(OpenLinkDialog).evaluate().isEmpty) continue;
        questions++;
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 300));
      }
      for (final part in [ReplyQuote, PreviewCard, ReactionsBar, ChatPicture]) {
        final found = find.descendant(of: row, matching: find.byType(part));
        if (found.evaluate().isEmpty) continue;
        await tester.ensureVisible(found.first);
        await tester.pump();
        await tester.tap(found.first);
        await settle(tester);
        if (find.byType(PictureViewer).evaluate().isNotEmpty) {
          await tester.tap(find.byTooltip('Close viewer'));
          await settle(tester);
          continue;
        }
        if (find.byType(OpenLinkDialog).evaluate().isEmpty) continue;
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 300));
      }
      final sounds = find.descendant(
        of: row,
        matching: find.byType(PlayButton),
      );
      for (var index = 0; index < sounds.evaluate().length; index++) {
        await tester.ensureVisible(sounds.at(index));
        await tester.pump();
        await tester.tap(sounds.at(index));
        await settle(tester);
      }
      for (final copy
          in find
              .descendant(of: row, matching: find.byType(CopyButton))
              .evaluate()
              .toList()) {
        await tester.ensureVisible(find.byWidget(copy.widget));
        await tester.pump();
        await tester.tap(find.byWidget(copy.widget));
        await tester.pump(const Duration(seconds: 3));
      }
      await tester.ensureVisible(said.first);
      await tester.pump();

      for (final action in ['Copy link', 'Copy', 'Share', 'Select text']) {
        await tester.longPressAt(
          tester.getTopLeft(said.first) + const Offset(8, 8),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(switch (find.text(action)) {
          final entry when entry.evaluate().isNotEmpty => entry.last,
          _ => find.text('View profile'),
        });
        await tester.pump(const Duration(milliseconds: 400));
      }
      if (find.byType(BottomSheet).evaluate().isNotEmpty) {
        readers++;
        await settle(tester);
        await tester.tapAt(const Offset(200, 10));
        await tester.pump(const Duration(milliseconds: 400));
      }
      await settle(tester);
    }
    return questions;
  }

  String named(String path) => 'https://$path.canary.example';

  for (final (level, name, originOf) in [
    (MediaLevel.off, 'by name', named),
    (MediaLevel.safe, 'by name', named),
    (MediaLevel.trustedSources, 'by name', named),
    (MediaLevel.trustedSources, 'on this device', (_) => canary.plainOrigin),
    (MediaLevel.trustedSources, 'with https', (_) => canary.secureOrigin),
  ]) {
    testWidgets('no stranger $name hears of a reader at ${level.name}', (
      tester,
    ) async {
      final messages = leakMessages(originOf);
      await show(
        tester,
        LeakChat(
          messages: messages,
          gate: gate,
          values: valuesWith(level),
          player: player,
        ),
      );
      expect(await useChat(tester, messages), greaterThan(20));
      expect(copies, greaterThan(messages.length ~/ 2));
      expect(readers, greaterThan(messages.length ~/ 2));
      expect(canary.lookups, isEmpty);
      expect(canary.requests, isEmpty);
      expect(watch.attempts, isEmpty);
      expect(opened, isEmpty);
    });
  }

  testWidgets('a file host cannot pass the reader on', (tester) async {
    canary.answer = (request) => request.response
      ..statusCode = HttpStatus.found
      ..headers.set('location', 'https://evil.example.test/a.png');
    final messages = leakMessages((path) => _fileHost);
    await show(
      tester,
      LeakChat(
        messages: messages,
        gate: gate,
        values: valuesWith(MediaLevel.trustedSources),
        player: player,
      ),
    );
    // What leaves the screen stops loading, so the first ones get their time.
    await hearSomething(tester);
    await useChat(tester, messages);
    await stopLoading(tester);
    expect(canary.lookups.toSet(), {'files.example.test'});
  });

  testWidgets('the viewer leads past what may not load', (tester) async {
    canary.answer = (request) => request.response.add(onePixelPng);
    final messages = leakMessages(
      (path) => path == 'image' || path == 'heading' ? _fileHost : named(path),
    );
    await show(
      tester,
      LeakChat(
        messages: messages,
        gate: gate,
        values: valuesWith(MediaLevel.trustedSources),
        player: player,
      ),
    );
    await hearSomething(tester);
    await settle(tester);
    await tester.tap(find.byType(ChatPicture).first);
    await settle(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next image'));
    await settle(tester);
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Open Link'));
    await settle(tester);
    expect(find.byType(OpenLinkDialog), findsOneWidget);
    expect(opened, isEmpty);
    expect(canary.lookups.toSet(), {'files.example.test'});
    await stopLoading(tester);
  });

  testWidgets('a list of emoji cannot name a stranger', (tester) async {
    canary.answer = (request) => request.response.write(
      '{"emoji": {"wave": {"url": "https://evil.example.test/a.png"}}}',
    );
    await show(
      tester,
      LeakChat(
        messages: [
          ...leakMessages((path) => _fileHost)
              .where((it) => it.path == 'emoji'),
        ],
        gate: gate,
        values: valuesWith(MediaLevel.trustedSources),
        player: player,
      ),
    );
    bool hasPack() => folder
        .listSync(recursive: true)
        .any((it) => it.path.endsWith('.json') && it.path.contains('/cache/'));
    for (var round = 0; !hasPack() && round < 100; round++) {
      await settle(tester);
    }
    expect(hasPack(), isTrue);
    await settle(tester);
    expect(canary.requests.map((it) => it.path), ['/pack.json']);
    expect(canary.lookups, ['files.example.test']);
    await stopLoading(tester);
  });

  group('the canary would notice', () {
    testWidgets('what a reader chose to load', (tester) async {
      final messages = leakMessages(named);
      await show(
        tester,
        LeakChat(
          messages: messages,
          gate: gate,
          values: valuesWith(MediaLevel.external),
          player: player,
        ),
      );
      await useChat(tester, messages);
      await stopLoading(tester);
      expect(
        canary.lookups,
        containsAll([
          for (final path in const [
            'image',
            'picture',
            'avatar',
            'emoji',
            'preview',
            'video',
            'audio',
          ])
            '$path.canary.example',
        ]),
      );
    });

    testWidgets('a picture that loads by itself', (tester) async {
      await show(
        tester,
        Image.network(
          '${canary.plainOrigin}/a.png',
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      );
      expect(watch.attempts, isNotEmpty);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      expect(canary.requests, isNotEmpty);
      // The client keeps its connection for a while.
      await tester.pump(const Duration(seconds: 20));
    });
  });
}

Iterable<Offset> _linksOf(RenderParagraph paragraph) sync* {
  final links = <TextRange>[];
  var at = 0;
  paragraph.text.visitChildren((span) {
    final length = span is TextSpan ? span.text?.length ?? 0 : 1;
    if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
      links.add(TextRange(start: at, end: at + length));
    }
    at += length;
    return true;
  });
  for (final link in links) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: link.start, extentOffset: link.end),
    );
    if (boxes.isEmpty) continue;
    yield paragraph.localToGlobal(boxes.first.toRect().center);
  }
}
