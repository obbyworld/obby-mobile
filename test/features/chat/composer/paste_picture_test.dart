import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/net/sample_files.dart';
import 'composer_fixture.dart';

const _copied = MethodChannel('world.obby.mobile/copied');

void main() {
  late File picture;

  /// What the clipboard has.
  String? text;
  late bool hasPicture;

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('copied');
    addTearDown(() => folder.deleteSync(recursive: true));
    picture = File('${folder.path}/1')..writeAsBytesSync(onePixelPng);
    text = null;
    hasPicture = true;
  });

  Future<ComposerFixture> start(
    WidgetTester tester, {
    List<String> fileHosts = const ['https://files.example.test'],
  }) async {
    tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        _copied,
        (call) async => switch (call.method) {
          'hasPicture' => hasPicture,
          _ => picture.path,
        },
      )
      ..setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => switch (call.method) {
          'Clipboard.hasStrings' => {'value': text != null},
          'Clipboard.getData' => {'text': text},
          _ => null,
        },
      );
    final it = await ComposerFixture.start(tester);
    await it.know(fileHosts: fileHosts);
    await it.show();
    await it.focus();
    return it;
  }

  List<String> filesIn(ComposerFixture it) => [
    for (final file in it.drafts.read(server, '#garden').attachments)
      file.split('/').last,
  ];

  final isPhoto = matches(RegExp(r'^photo-\d{4}-\d\d-\d\d-\d{6}\.png$'));

  Future<void> pasteWithKeys(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('the menu pastes a picture', (tester) async {
    final it = await start(tester);
    await tester.longPress(it.field);
    await tester.pumpAndSettle();
    expect(filesIn(it), isEmpty);
    await tester.tap(find.text('Paste image'));
    await it.hearFromEngine();
    await it.finishAttaching();
    expect(filesIn(it), [isPhoto]);
    expect(find.text('Paste image'), findsNothing);
  });

  testWidgets('the menu offers no picture when there is none', (tester) async {
    hasPicture = false;
    text = 'words';
    final it = await start(tester);
    await tester.longPress(it.field);
    await tester.pumpAndSettle();
    expect(find.text('Paste'), findsOne);
    expect(find.text('Paste image'), findsNothing);
  });

  testWidgets('keys paste a picture, and rather a text', (tester) async {
    final it = await start(tester);
    await pasteWithKeys(tester);
    await it.hearFromEngine();
    await it.finishAttaching();
    expect(filesIn(it), [isPhoto]);
    text = 'words';
    await pasteWithKeys(tester);
    await it.hearFromEngine();
    expect(it.text, 'words');
    expect(filesIn(it), hasLength(1));
  });

  testWidgets('a picture from the keyboard joins the message', (tester) async {
    final it = await start(tester);
    Future<void> insert(List<int>? data) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.textInput.name,
        SystemChannels.textInput.codec.encodeMethodCall(
          MethodCall('TextInputClient.performAction', [
            -1,
            'TextInputAction.commitContent',
            {
              'mimeType': 'image/png',
              'uri': 'content://keyboard.example/1',
              'data': ?data,
            },
          ]),
        ),
        (_) {},
      );
      final wheel = find.byType(CircularProgressIndicator);
      do {
        await it.hearFromEngine();
      } while (wheel.evaluate().isNotEmpty);
    }

    await insert(onePixelPng);
    await it.finishAttaching();
    expect(filesIn(it), [isPhoto]);
    await insert(null);
    expect(find.text('Could not load this file'), findsOne);
  });

  testWidgets('a chat that takes no picture says so, and keeps it', (
    tester,
  ) async {
    final it = await start(tester, fileHosts: const []);
    await pasteWithKeys(tester);
    await it.hearFromEngine();
    await it.finishAttaching();
    expect(find.text('This server does not support that'), findsOne);
    expect(filesIn(it), [isPhoto]);
  });
}
