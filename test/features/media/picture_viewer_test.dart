import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';
import 'package:obby_mobile/features/media/viewer/copy_picture.dart';
import 'package:obby_mobile/features/media/viewer/picture_viewer.dart';
import 'package:obby_mobile/features/media/viewer/zoomable_picture.dart';

import '../../../tool/demo/messages.dart';
import '../../data/net/sample_files.dart';
import 'media_rig.dart';

void main() {
  final messages = [
    demoMessage('iris', '$files/a.png'),
    demoMessage('mallory', '$stranger/cat.png'),
    demoMessage(
      'theo',
      'Two more $files/b.png $files/c.png',
      after: const Duration(minutes: 1),
    ),
  ];

  Future<void> open(
    WidgetTester tester,
    MediaRig rig, {
    int at = 1,
    TextDirection direction = TextDirection.ltr,
  }) async {
    for (final name in ['a', 'b', 'c']) {
      await rig.paint(tester, '/$name.png', const Size(1200, 900));
    }
    await rig.show(tester, messages, direction: direction);
    await rig.pictures(tester, 3);
    await tester.tap(find.byType(ChatPicture).at(at));
    await tester.pumpAndSettle();
    await _arrived(tester, rig);
  }

  testMedia('leads through the pictures of the chat', (tester, rig) async {
    await open(tester, rig);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('theo'), findsOneWidget);

    await tester.tap(find.byTooltip('Next image'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
    expect(_buttonOf(tester, 'Next image').onPressed, isNull);

    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('iris'), findsOneWidget);
    expect(rig.requested, unorderedEquals(['/a.png', '/b.png', '/c.png']));
  });

  testMedia('two taps enlarge a picture where they were', (tester, rig) async {
    await open(tester, rig);
    const spot = Offset(90, 400);
    await _doubleTap(tester, spot);
    final large = _matrixOf(tester);
    expect(large.getMaxScaleOnAxis(), closeTo(3, 0.01));
    expect(MatrixUtils.transformPoint(large, spot), spot);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    expect(_matrixOf(tester).getTranslation().x, isNot(large.storage[12]));

    await _doubleTap(tester, spot);
    expect(_matrixOf(tester).getMaxScaleOnAxis(), 1);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
  });

  testMedia('two fingers enlarge a picture', (tester, rig) async {
    await open(tester, rig);
    final left = await tester.startGesture(const Offset(160, 400));
    final right = await tester.startGesture(const Offset(200, 400));
    await tester.pump();
    for (var step = 0; step < 10; step++) {
      await left.moveBy(const Offset(-10, 4));
      await right.moveBy(const Offset(10, 4));
      await tester.pump();
    }
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(_matrixOf(tester).getMaxScaleOnAxis(), greaterThan(2));
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testMedia('a pull closes it and shows the chat behind', (tester, rig) async {
    await open(tester, rig);
    expect(find.byType(ChatRow), findsNothing);

    final finger = await tester.startGesture(const Offset(180, 400));
    await finger.moveBy(const Offset(0, 30));
    await finger.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(find.byType(ChatRow), findsWidgets);
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.byType(PictureViewer), findsOneWidget);
    expect(find.byType(ChatRow), findsNothing);

    await tester.drag(find.byType(PageView), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.byType(PictureViewer), findsNothing);
  });

  testMedia('a tap hides what is over the picture', (tester, rig) async {
    await open(tester, rig);
    await tester.tapAt(const Offset(180, 400));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Save').hitTestable(), findsNothing);
    await tester.tapAt(const Offset(180, 400));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Save').hitTestable(), findsOneWidget);
  });

  testMedia('a keyboard leads through it', (tester, rig) async {
    await open(tester, rig, direction: TextDirection.rtl);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PictureViewer), findsNothing);
  });

  testMedia('its picture leaves the memory with it', (tester, rig) async {
    await open(tester, rig);
    final cache = PaintingBinding.instance.imageCache;
    final most = cache.currentSizeBytes;
    await tester.tap(find.byTooltip('Close viewer'));
    await tester.pumpAndSettle();
    expect(most - cache.currentSizeBytes, 1200 * 900 * 4);
  });

  testMedia('a deleted message and one without its key show nothing', (
    tester,
    rig,
  ) async {
    await rig.paint(tester, '/a.png', const Size(1200, 900));
    await rig.show(tester, [
      demoMessage('iris', '$files/a.png'),
      demoMessage(
        'theo',
        '$files/b.png',
        redacted: const Redaction(by: 'theo'),
      ),
      demoMessage(
        'ada',
        '$files/c.png',
        encryption: const MessageEncryptionUnreadable(),
      ),
    ]);
    await rig.pictures(tester, 1);
    await tester.tap(find.byType(ChatPicture));
    await tester.pumpAndSettle();
    expect(find.byType(PictureViewer), findsOneWidget);
    expect(find.byTooltip('Next image'), findsNothing);
    expect(rig.requested, ['/a.png']);
  });

  testMedia('a picture is shown as a whole after the screen turned', (
    tester,
    rig,
  ) async {
    await open(tester, rig);
    await _doubleTap(tester, const Offset(300, 620));
    expect(_matrixOf(tester).getMaxScaleOnAxis(), closeTo(3, 0.01));
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpAndSettle();
    expect(_matrixOf(tester), Matrix4.identity());
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
  });

  testMedia('a page asks for what is allowed when it is shown', (
    tester,
    rig,
  ) async {
    await open(tester, rig);
    rig.loseFiles();
    PaintingBinding.instance.imageCache.clear();
    rig.canary.forget();
    await tester.runAsync(() async {
      rig.values.of(Setting.fileHosts, server: 'net').value = const [];
      await rig.values.file.save();
    });
    await tester.pump();
    expect(find.byType(ZoomablePicture), findsNothing);
    expect(find.text('Could not load this image'), findsOne);
    expect(find.byTooltip('Save'), findsNothing);
    await tester.tap(find.byTooltip('Next image'));
    await tester.pumpAndSettle();
    expect(rig.canary.heardNothing, isTrue);
  });

  testMedia('a picture goes with its message', (tester, rig) async {
    await open(tester, rig, at: 0);
    (rig.scope.messages as ValueNotifier<List<ChatMessage>>).value = [
      demoMessage(
        'iris',
        '$files/a.png',
        redacted: const Redaction(by: 'iris'),
      ),
      ...messages.skip(1),
    ];
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(find.byTooltip('Save'), findsNothing);
    await tester.tap(find.byTooltip('Next image'));
    await tester.pumpAndSettle();
    expect(find.byType(ZoomablePicture), findsOne);
  });

  testMedia('a picture that failed can be tried again', (tester, rig) async {
    await rig.paint(tester, '/a.png', const Size(1200, 900));
    await rig.show(tester, [
      demoMessage('iris', '$files/a.png'),
      demoMessage('theo', '$files/b.png'),
    ]);
    await rig.pictures(tester, 1);
    await tester.tap(find.byType(ChatPicture).first);
    await tester.pumpAndSettle();
    await _arrived(tester, rig);
    await rig.until(tester, () => _buttonOf(tester, 'Save').onPressed != null);

    await tester.tap(find.byTooltip('Next image'));
    await tester.pumpAndSettle();
    await rig.until(
      tester,
      () => find.text('This image has expired').evaluate().isNotEmpty,
    );
    for (final button in ['Save', 'Share', 'Copy']) {
      expect(_buttonOf(tester, button).onPressed, isNull);
    }
    await rig.paint(tester, '/b.png', const Size(1200, 900));
    await tester.tap(find.text('Try again'));
    await _arrived(tester, rig);
    await rig.until(tester, () => _buttonOf(tester, 'Save').onPressed != null);
    expect(rig.requested, unorderedEquals(['/a.png', '/b.png', '/b.png']));
  });

  group('gives the picture away:', () {
    late List<MethodCall> calls;
    late Map<String, Object?> answers;
    late List<List<int>> shared;
    late Directory caches;

    setUp(() {
      calls = [];
      shared = [];
      caches = Directory.systemTemp.createTempSync('caches');
      addTearDown(() => caches.deleteSync(recursive: true));
      answers = {
        'requestPermission': true,
        'shareFiles': 'dev.fluttercommunity.plus/share/unavailable',
        'share': 'dev.fluttercommunity.plus/share/unavailable',
      };
    });

    void listen(WidgetTester tester) {
      for (final name in [
        'gal',
        'dev.fluttercommunity.plus/share',
        'world.obby.mobile/privacy',
        'plugins.flutter.io/path_provider',
      ]) {
        final channel = MethodChannel(name);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            if (call.method == 'getTemporaryDirectory') return caches.path;
            calls.add(call);
            if (call.arguments
                case final String path || {'path': final String path}) {
              shared.add(File(path).readAsBytesSync());
            }
            if (answers[call.method] case final Exception error) throw error;
            return answers[call.method];
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          ),
        );
      }
    }

    testMedia('save', (tester, rig) async {
      listen(tester);
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Save'));
      await rig.until(tester, () => find.text('Saved').evaluate().isNotEmpty);
      final path = (calls.last.arguments as Map)['path'] as String;
      expect(path, endsWith('/a.png'));
      expect(shared.single, isNotEmpty);
      expect(File(path).parent.existsSync(), isFalse);
    });

    testMedia('save without a permission', (tester, rig) async {
      listen(tester);
      answers['requestPermission'] = false;
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Save'));
      await rig.until(
        tester,
        () => find.textContaining('Allow access').evaluate().isNotEmpty,
      );
      expect(calls.map((it) => it.method), ['requestPermission']);
    });

    testMedia('save to a full device', (tester, rig) async {
      listen(tester);
      answers['putImage'] = PlatformException(code: 'NOT_ENOUGH_SPACE');
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Save'));
      await rig.until(
        tester,
        () => find.text('Could not save this file').evaluate().isNotEmpty,
      );
    });

    testMedia('share', (tester, rig) async {
      listen(tester);
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Share'));
      await rig.until(tester, () => calls.isNotEmpty);
      final asked = calls.single.arguments as Map;
      expect((asked['paths'] as List).single, endsWith('/a.png'));
      expect(asked['mimeTypes'], ['image/png']);
      expect(asked['originWidth'], 48);
    });

    testMedia('copy', (tester, rig) async {
      debugDefaultTargetPlatformOverride = .iOS;
      listen(tester);
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Copy'));
      await rig.until(tester, () => find.text('Copied').evaluate().isNotEmpty);
      expect(calls.last.method, 'copyPicture');
      expect(shared.single.sublist(1, 4), 'PNG'.codeUnits);
      expect(caches.listSync(recursive: true).whereType<File>(), isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });

    testMedia('the file of a copy goes once the clipboard has another', (
      tester,
      rig,
    ) async {
      Iterable<File> onDisk() =>
          caches.listSync(recursive: true).whereType<File>();
      void comeBack() {
        const [
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ].forEach(tester.binding.handleAppLifecycleStateChanged);
      }

      listen(tester);
      answers['needsCopiedPicture'] = true;
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Copy'));
      await rig.until(tester, () => find.text('Copied').evaluate().isNotEmpty);
      calls.clear();
      final watch = watchCopiedPicture(hasWindow: true);
      addTearDown(watch.dispose);
      await tester.pump();
      comeBack();
      await rig.until(tester, () => calls.length == 2);
      await tester.pump();
      expect(onDisk(), hasLength(1));
      answers['needsCopiedPicture'] = false;
      comeBack();
      await rig.until(tester, () => onDisk().isEmpty);
    });

    testMedia('a system that says so itself is not repeated', (
      tester,
      rig,
    ) async {
      listen(tester);
      answers['confirmsCopies'] = true;
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Copy'));
      await rig.until(tester, () => shared.isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Copied'), findsNothing);
    });

    testMedia('and what we say hides no button', (tester, rig) async {
      listen(tester);
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Save'));
      await rig.until(tester, () => find.text('Saved').evaluate().isNotEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byTooltip('Save').hitTestable(), findsOne);
      expect(
        tester.getRect(find.byType(SnackBar)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byTooltip('Save')).top),
      );
    });

    testMedia('one that is too large to show', (tester, rig) async {
      listen(tester);
      rig.serve('/a.gif', gif(8000, 5001));
      await rig.show(tester, [demoMessage('iris', '$files/a.gif')]);
      const reason = 'This image is too large to show';
      await rig.until(tester, () => find.text(reason).evaluate().isNotEmpty);
      await rig.until(
        tester,
        () => _buttonOf(tester, 'Save').onPressed != null,
      );
      await tester.tap(find.byTooltip('Save'));
      await rig.until(tester, () => find.text('Saved').evaluate().isNotEmpty);
      expect(shared, hasLength(1));

      await tester.tapAt(
        tester.getTopLeft(find.byType(ChatPicture)) + const Offset(9, 9),
      );
      await tester.pumpAndSettle();
      await rig.until(tester, () => find.text(reason).evaluate().isNotEmpty);
      expect(find.byType(PictureViewer), findsOne);
      expect(find.text('Try again'), findsNothing);
    });

    testMedia('only once at a time', (tester, rig) async {
      listen(tester);
      await open(tester, rig, at: 0);
      await tester.tap(find.byTooltip('Copy'));
      await tester.tap(find.byTooltip('Copy'));
      await rig.until(tester, () => find.text('Copied').evaluate().isNotEmpty);
      expect(shared, hasLength(1));
    });
  });
}

Future<void> _arrived(WidgetTester tester, MediaRig rig) => rig.until(
  tester,
  () => tester
      .widgetList<RawImage>(
        find.descendant(
          of: find.byType(ZoomablePicture),
          matching: find.byType(RawImage),
        ),
      )
      .any((it) => it.image?.width == 1200),
);

Future<void> _doubleTap(WidgetTester tester, Offset spot) async {
  await tester.tapAt(spot);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(spot);
  await tester.pumpAndSettle();
}

Matrix4 _matrixOf(WidgetTester tester) => tester
    .widget<InteractiveViewer>(find.byType(InteractiveViewer))
    .transformationController!
    .value;

IconButton _buttonOf(WidgetTester tester, String tooltip) => tester.widget(
  find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)),
);
