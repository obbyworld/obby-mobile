import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/app/shell/chat_media.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/spotlight.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/media/player/media_player.dart';
import 'package:obby_mobile/features/media/player/mini_player.dart';
import 'package:obby_mobile/features/media/player/small_window.dart';
import 'package:obby_mobile/features/media/player/system_controls.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../tool/demo/fake_players.dart';
import '../../../tool/demo/messages.dart';
import '../../../tool/leak_chat/canary.dart';

const files = 'https://files.example.test';
const stranger = 'https://stranger.example.test';

/// A widget test with a [MediaRig] of its own.
@isTest
void testMedia(
  String name,
  Future<void> Function(WidgetTester tester, MediaRig rig) body,
) => testWidgets(name, (tester) async {
  final rig = (await tester.runAsync(MediaRig.open))!;
  addTearDown(rig.close);
  await body(tester, rig);
  rig.player.stop();
  await tester.pumpWidget(const SizedBox());
  rig.gate.close();
  // A write that the test began goes on only while we pump.
  var isSaved = false;
  unawaited(rig.values.file.save().then((_) => isSaved = true));
  await rig.until(tester, () => isSaved);
  // The loads and connections that were open hold timers of up to a minute.
  await tester.pump(const Duration(minutes: 1));
  PaintingBinding.instance.imageCache.clear();
});

/// The media of one server, with a file host that serves [answers].
final class MediaRig {
  new _(this.canary, this._folder) {
    gate = Gate(cacheDirectory: _cache, network: canary.network);
    values = ValueStore.open(File('${_folder.path}/values.json'));
    values.of(Setting.fileHosts, server: 'net').value = [files];
    media = ServerMedia(values, gate, 'net');
    VideoPlayerPlatform.instance = players;
    canary.answer = (request) async {
      final answer = answers[request.uri.path];
      if (answer == null) {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        await answer(request);
      }
    };
  }

  static Future<MediaRig> open() async => MediaRig._(
    await Canary.start(),
    await Directory.systemTemp.createTemp('media'),
  );

  final Canary canary;
  final Directory _folder;
  late final _cache = Directory('${_folder.path}/cache');
  final answers = <String, Future<void> Function(HttpRequest request)>{};
  late final Gate gate;
  late final ValueStore values;
  late final ServerMedia media;
  final MediaPlayer player = MediaPlayer();
  final players = FakePlayers();

  final ValueNotifier<Spotlight?> call = ValueNotifier(null);

  /// The messages the reader went to from the mini player.
  final shown = <Playable>[];

  late final chat = ChatMedia(media, player, '#general');

  /// What the chat that is shown last works with.
  late ChatScope scope;

  void serve(String path, List<int> bytes) => answers[path] = (request) async {
    request.response.contentLength = bytes.length;
    request.response.add(bytes);
  };

  final _sender = ObbyClient(const Config(nick: 'iris'))
    ..seedRandom(Uint8List(32));

  /// A message with [content], which the host has encrypted, as the file
  /// [name].
  ChatMessage encrypted(
    String name,
    List<int> content, {
    required String mime,
    String caption = '',
    String host = files,
    String? msgid,
    bool isAltered = false,
  }) {
    final (:key, :nonce, :upload) = _sender.encryptFile(
      Uint8List.fromList(content),
    );
    if (isAltered) upload.last ^= 1;
    final path = '/${Uri.encodeComponent(name)}.obb';
    serve(path, upload);
    return demoMessage(
      'iris',
      caption,
      msgid: msgid,
      encryption: MessageEncryptionFile(
        file: EncryptedFile(
          url: '$host$path',
          key: key,
          nonce: nonce,
          mime: mime,
          name: name,
          size: content.length,
        ),
      ),
    );
  }

  Future<void> paint(
    WidgetTester tester,
    String path,
    Size size, {
    double hue = 210,
  }) async => serve(
    path,
    (await tester.runAsync(() => paintedPicture(size, hue: hue)))!,
  );

  /// The files on the device.
  Iterable<File> get kept => _cache.existsSync()
      ? _cache.listSync(recursive: true).whereType<File>()
      : const [];

  /// Neither the host nor the device has a file any more.
  void loseFiles() {
    answers.clear();
    for (final file in kept) {
      file.deleteSync();
    }
  }

  Iterable<String> get requested => canary.requests.map((it) => it.path);

  Future<void> close() async {
    player.dispose();
    media.dispose();
    _sender.close();
    await values.file.save();
    await canary.stop();
    await _folder.delete(recursive: true);
  }

  /// Shows [messages] as a chat does.
  Future<void> show(
    WidgetTester tester,
    List<ChatMessage> messages, {
    Size size = const Size(360, 800),
    double density = 1,
    double textScale = 1,
    Brightness brightness = Brightness.dark,
    TextDirection direction = TextDirection.ltr,
    String language = 'en',
  }) async {
    tester.view
      ..physicalSize = size * density
      ..devicePixelRatio = density;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    scope = demoScope(people: demoPeople, media: chat, messages: messages);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: obbyTheme(brightness),
        locale: Locale(language),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        builder: (context, child) => Directionality(
          textDirection: direction,
          child: SmallWindow(
            player,
            call: call,
            callBuilder: (_) => const Text('call'),
            child: SystemControls(player, child: child!),
          ),
        ),
        home: Scaffold(
          body: Column(
            children: [
              MiniPlayer(player, onShow: shown.add),
              Expanded(
                child: ListenableBuilder(
                  listenable: media,
                  builder: (_, _) => ListView(
                    children: [
                      for (final line in linesOf(
                        demoSaved(messages),
                        fold: scope.fold,
                        hides: (_) => false,
                      ))
                        ChatRow(line, scope: scope),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Lets the network and the disk work until [isRight].
  Future<void> until(WidgetTester tester, bool Function() isRight) async {
    for (var round = 0; !isRight() && round < 400; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(isRight(), isTrue);
  }

  /// Waits for [count] pictures on the screen.
  Future<void> pictures(WidgetTester tester, int count) => until(
    tester,
    () =>
        tester
            .widgetList<RawImage>(find.byType(RawImage))
            .where((it) => it.image != null)
            .length ==
        count,
  );
}

Future<void> loadFonts() async {
  for (final (family, asset) in [
    ('Recursive', 'assets/fonts/Recursive.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
  }
}

/// A landscape in the colour [hue], so that a golden shows what was cut off.
/// Each [grain] is a dot, which makes the file larger.
Future<Uint8List> paintedPicture(
  Size size, {
  double hue = 210,
  int grain = 0,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final Size(:width, :height) = size;
  Color shade(double saturation, double lightness) =>
      HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
  canvas
    ..drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [shade(0.6, 0.45), shade(0.7, 0.85)],
        ).createShader(Offset.zero & size),
    )
    ..drawCircle(
      Offset(width * 0.75, height * 0.3),
      size.shortestSide * 0.1,
      Paint()..color = shade(0.9, 0.95),
    );
  for (final (peak, base, tone) in [
    (Offset(width * 0.3, height * 0.35), 0.9, 0.35),
    (Offset(width * 0.7, height * 0.55), 0.7, 0.22),
  ]) {
    canvas.drawPath(
      Path()
        ..moveTo(peak.dx - width * base / 2, height)
        ..lineTo(peak.dx, peak.dy)
        ..lineTo(peak.dx + width * base / 2, height),
      Paint()..color = shade(0.4, tone),
    );
  }
  final random = Random(1);
  canvas.drawPoints(
    ui.PointMode.points,
    [
      for (var i = 0; i < grain; i++)
        Offset(random.nextDouble() * width, random.nextDouble() * height),
    ],
    Paint()
      ..color = Colors.white30
      ..strokeWidth = 8,
  );
  final image = await recorder.endRecording().toImage(
    width.round(),
    height.round(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}
