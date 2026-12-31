import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/player/mini_player.dart';
import 'package:obby_mobile/features/media/player/sound_row.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../tool/demo/fake_players.dart';
import '../data/net/sample_files.dart';
import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  testWidgets('a chat shows the pictures and the emoji of its file host, '
      'without asking twice', (tester) async {
    final asked = <String>[];
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    host.defaultResponseHeaders.clear();
    host.listen((request) {
      asked.add(request.uri.path);
      request.response.add(
        request.uri.path == '/pack.json'
            ? '{"emoji": {"wave": {"url": "wave.png"}}}'.codeUnits
            : onePixelPng,
      );
      unawaited(request.response.close());
    });
    final files = 'http://127.0.0.1:${host.port}';
    final tea = HistoryServer()..add(1);
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: (client, line) {
        if (line.startsWith('USER')) {
          client.say(
            ':irc.test 005 maya draft/FILEHOST=$files '
            'draft/EMOJI=$files/pack.json :are supported',
          );
        }
        return tea.answer(client, line);
      },
    );
    final folders = await phoneOn(
      server.port,
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = '#tea',
    );
    int shown() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .where((it) => it.image != null)
        .length;

    await tester.open(folders);
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last
      ..say('@msgid=p :bob!u@h PRIVMSG #tea :$files/a.png')
      ..say('@msgid=e :bob!u@h PRIVMSG #tea :hello :wave:');
    await tester.until(() => shown() == 2);
    expect(find.byType(ChatPicture), findsOne);
    expect(find.byType(SmallPicture), findsOne);
    expect(asked, unorderedEquals(['/a.png', '/pack.json', '/wave.png']));
    await tester.leave();
  });

  testWidgets('a quote of an ignored person shows no text and no picture', (
    tester,
  ) async {
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    host.defaultResponseHeaders.clear();
    host.listen((request) {
      request.response.add(onePixelPng);
      unawaited(request.response.close());
    });
    final files = 'http://127.0.0.1:${host.port}';
    final tea = HistoryServer()..add(1);
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: (client, line) {
        if (line.startsWith('USER')) {
          client.say(':irc.test 005 maya draft/FILEHOST=$files :are supported');
        }
        return tea.answer(client, line);
      },
    );
    final folders = await phoneOn(
      server.port,
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = '#tea',
    );
    final values = await tester.open(folders);
    final ignored = values.of(Setting.ignoreList);
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last
      ..say('@msgid=p :eve!u@bad.example PRIVMSG #tea :look $files/a.png')
      ..say('@msgid=r;+draft/reply=p :bob!u@h PRIVMSG #tea :nice');

    final quote = find.byType(ReplyQuote);
    final picture = find.descendant(
      of: quote,
      matching: find.byType(SmallPicture),
    );
    Finder says(String text) => find.descendant(
      of: quote,
      matching: find.textContaining(text, findRichText: true),
    );
    for (final pattern in ['eve!*@*', '*!*@bad.example']) {
      await tester.until(() => picture.evaluate().isNotEmpty);
      expect(says('look'), findsOne);
      expect(says('eve'), findsOne);
      ignored.value = [pattern];
      await tester.until(() => find.byType(ChatPicture).evaluate().isEmpty);
      expect(quote, findsOne);
      expect(picture, findsNothing);
      expect(says('look'), findsNothing);
      expect(says('eve'), findsNothing);
      ignored.value = [];
    }
    await tester.leave();
  });

  testWidgets('a sound goes on in another chat, and leads back', (
    tester,
  ) async {
    final players = VideoPlayerPlatform.instance = FakePlayers();
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    host.listen((request) {
      request.response.headers.removeAll(HttpHeaders.contentTypeHeader);
      request.response.add(webmSound());
      unawaited(request.response.close());
    });
    final files = 'http://127.0.0.1:${host.port}';
    final tea = HistoryServer()..add(1);
    var isDeleted = false;
    final server = await ScriptedServer.start(
      offers: '${HistoryServer.offers} draft/message-redaction',
      answer: (client, line) {
        if (isDeleted && line.contains('CHATHISTORY LATEST #tea')) {
          client
            ..say(
              '${line.split(' ').first} :irc.test BATCH +d chathistory #tea',
            )
            ..say('@batch=d;msgid=r :bob!u@h REDACT #tea q')
            ..say(':irc.test BATCH -d');
          return true;
        }
        if (line.startsWith('USER')) {
          client.say(':irc.test 005 maya draft/FILEHOST=$files :are supported');
        }
        return tea.answer(client, line);
      },
    );
    final folders = await phoneOn(
      server.port,
      channels: ['#tea', '#cats'],
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = '#tea',
    );
    await tester.open(folders);
    await tester.until(() => hasJoined(server, '#cats'));
    server.clients.last.say(
      '@msgid=p :bob!u@h PRIVMSG #tea :$files/voice-message-1.webm',
    );
    await tester.until(() => find.byType(SoundRow).evaluate().isNotEmpty);
    await tester.tap(find.byTooltip('Play'));
    await tester.until(() => players.isPlaying);
    final strip = find.descendant(
      of: find.byType(MiniPlayer),
      matching: find.text('Voice message'),
    );
    expect(strip, findsNothing);

    await tester.tapText('cats');
    await tester.until(() => strip.evaluate().isNotEmpty);
    expect(find.byType(SoundRow), findsNothing);
    expect(strip, findsOne);
    expect(players.isPlaying, isTrue);

    await tester.tap(strip);
    await tester.until(() => find.byType(SoundRow).evaluate().isNotEmpty);
    await tester.until(() => strip.evaluate().isEmpty);
    expect(players.isPlaying, isTrue);
    expect(players.opened, hasLength(1));

    final Startup(:calls, :connections) = tester
        .state<ObbyAppState>(find.byType(ObbyApp))
        .startup!;
    calls.join(connections!['one']!, '^talk');
    await tester.until(() => !players.isPlaying);
    calls.leave();
    await tester.pump(const Duration(milliseconds: 100));
    expect((players.alive, players.isPlaying), (1, false));

    await tester.tapText('cats');
    server.clients.last.say(':bob!u@h REDACT #tea p');
    await tester.until(() => players.alive == 0);
    expect(strip, findsNothing);

    server.clients.last.say(
      '@msgid=q :bob!u@h PRIVMSG #tea :$files/voice-message-2.webm',
    );
    await tester.tapText('tea');
    await tester.until(() => find.byType(SoundRow).evaluate().isNotEmpty);
    await tester.tap(find.byTooltip('Play'));
    await tester.until(() => players.isPlaying);
    await tester.tapText('cats');
    isDeleted = true;
    unawaited(server.clients.last.hangUp());
    await tester.until(() => players.alive == 0);
    await tester.leave();
    expect(players.alive, 0);
  });

  group('a picture', () {
    late HttpServer host;
    late ScriptedServer server;
    late AppFolders folders;

    setUp(() async {
      host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => host.close(force: true));
      host.defaultResponseHeaders.clear();
      host.listen((request) {
        request.response.add(onePixelPng);
        unawaited(request.response.close());
      });
      final tea = HistoryServer()..add(1);
      server = await ScriptedServer.start(
        offers: HistoryServer.offers,
        answer: (client, line) {
          if (line.startsWith('USER')) {
            client.say(
              ':irc.test 005 maya draft/FILEHOST=http://127.0.0.1:${host.port} '
              ':are supported',
            );
          }
          return tea.answer(client, line);
        },
      );
    });

    List<File> pictures() {
      final media = Directory('${folders.noBackup.path}/media');
      if (!media.existsSync()) return const [];
      try {
        return media.listSync(recursive: true).whereType<File>().toList();
      } on PathNotFoundException {
        // The app deletes while we look, so we have to look again.
        return pictures();
      }
    }

    Future<Startup> showPicture(
      WidgetTester tester, {
      required bool keepsHistory,
    }) async {
      folders = await phoneOn(
        server.port,
        change: (values) => values
          ..of(Setting.openChat, server: 'one').value = '#tea'
          ..of(Setting.keepHistory).value = keepsHistory,
      );
      await tester.open(folders);
      await tester.until(() => hasJoined(server, '#tea'));
      server.clients.last.say(
        '@msgid=p :bob!u@h PRIVMSG #tea :http://127.0.0.1:${host.port}/a.png',
      );
      await tester.until(() => pictures().isNotEmpty);
      return tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    }

    testWidgets('leaves the status bar as it was', (tester) async {
      await showPicture(tester, keepsHistory: true);
      Brightness? icons() => SystemChrome.latestStyle?.statusBarIconBrightness;
      await tester.until(() => find.byType(ChatPicture).evaluate().isNotEmpty);
      expect(icons(), Brightness.dark);
      await tester.tap(find.byType(ChatPicture));
      await tester.until(() => icons() == Brightness.light);
      await tester.binding.handlePopRoute();
      await tester.until(() => icons() == Brightness.dark);
      await tester.leave();
    });

    testWidgets('goes with its server', (tester) async {
      final startup = await showPicture(tester, keepsHistory: true);
      await tester.runAsync(() => startup.connections!.forget('one'));
      expect(pictures(), isEmpty);
      await tester.leave();
    });

    testWidgets('goes when everything is cleared', (tester) async {
      final startup = await showPicture(tester, keepsHistory: true);
      final decoded = PaintingBinding.instance.imageCache;
      await tester.until(() => decoded.currentSize > 0);
      await tester.runAsync(startup.connections!.clearHistory);
      expect(pictures(), isEmpty);
      expect(decoded.currentSize, 0);
      await tester.leave();
    });

    testWidgets('goes with a chat without a history when it closes', (
      tester,
    ) async {
      final startup = await showPicture(tester, keepsHistory: false);
      await tester.pumpWidget(const SizedBox());
      await tester.until(() => pictures().isEmpty);
      await startup.close();
      await startup.values.file.save();
    });
  });
}
