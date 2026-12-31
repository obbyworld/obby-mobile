import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../../../../tool/demo/fake_file_picker.dart';
import '../../../data/net/sample_files.dart';
import 'composer_fixture.dart';

const _host = ['https://files.example.test/put'];

class _Cameras extends ImagePickerPlatform {
  /// An error only reaches the zone of the test when it starts there.
  late final Completer<List<XFile>> chosen = Completer();
  LostDataResponse lost = LostDataResponse.empty();

  @override
  Future<List<XFile>> getMedia({required MediaOptions options}) {
    // With all its metadata, iOS asks for the whole library.
    expect(options.imageOptions.requestFullMetadata, isFalse);
    return chosen.future;
  }

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    expect(source, ImageSource.camera);
    expect(options.requestFullMetadata, isFalse);
    return (await chosen.future).firstOrNull;
  }

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async => (await chosen.future).firstOrNull;

  @override
  Future<LostDataResponse> getLostData() async => lost;
}

void main() {
  late FakeFilePicker files;
  late _Cameras cameras;
  late Directory folder;
  setUp(() {
    FilePickerPlatform.instance = files = FakeFilePicker();
    ImagePickerPlatform.instance = cameras = _Cameras();
    folder = Directory.systemTemp.createTempSync('phone');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<ComposerFixture> start(WidgetTester tester) async {
    final it = await ComposerFixture.start(tester);
    await it.know(fileHosts: _host);
    await it.show();
    return it;
  }

  for (final (chat, state, isPublic) in const [
    ('#garden', EncryptionStateNone(), true),
    ('bob', EncryptionStateNone(), true),
    (
      'bob',
      EncryptionStateEstablished(verified: false, peerClosed: false),
      false,
    ),
    ('bob', EncryptionStateNegotiating(), false),
  ]) {
    testWidgets('warns of public files in $chat with ${state.runtimeType}: '
        '$isPublic', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.know(
        fileHosts: _host,
        targets: [targetOf(chat, encryption: state)],
      );
      await it.show(chat: chat);
      await tester.tap(find.byTooltip('Attach'));
      await tester.pumpAndSettle();
      expect(find.text('Choose file'), findsOne);
      expect(
        find.text('Anyone with the link can open your files'),
        isPublic ? findsOne : findsNothing,
      );
    });
  }

  String fileNamed(String name, List<int> content) =>
      (File('${folder.path}/$name')..writeAsBytesSync(content)).path;

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('Attach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    // A picture that loads turns a wheel that never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  List<String> filesIn(ComposerFixture it) => [
    for (final file in it.drafts.read(server, '#garden').attachments)
      file.split('/').last,
  ];

  testWidgets('photos get our own names', (tester) async {
    final it = await start(tester);
    await choose(tester, 'Choose photos or videos');
    expect(find.byType(CircularProgressIndicator), findsOne);
    cameras.chosen.complete([
      XFile(fileNamed('IMG_0815.png', onePixelPng)),
      XFile(fileNamed('IMG_0816.png', onePixelPng)),
    ]);
    await it.hearFromEngine();
    await it.finishAttaching();
    expect(filesIn(it), [
      matches(RegExp(r'^photo-\d{4}-\d\d-\d\d-\d{6}-1\.png$')),
      matches(RegExp(r'^photo-\d{4}-\d\d-\d\d-\d{6}-2\.png$')),
    ]);
  });

  testWidgets('files keep the names the reader gave them', (tester) async {
    final it = await start(tester);
    files.chosen = [fileNamed('notes for bob.txt', 'words'.codeUnits)];
    await choose(tester, 'Choose file');
    await it.finishAttaching();
    expect(filesIn(it), ['notes for bob.txt']);
  });

  testWidgets('nothing changes when the reader takes no photo', (tester) async {
    final it = await start(tester);
    await choose(tester, 'Take photo');
    cameras.chosen.complete(const []);
    await it.hearFromEngine();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(filesIn(it), isEmpty);
    expect(
      it.values.of(Setting.picking, server: server, chat: '#garden').value,
      isFalse,
    );
  });

  testWidgets('says what to allow when the camera is refused', (tester) async {
    final it = await start(tester);
    await choose(tester, 'Record video');
    cameras.chosen.completeError(
      PlatformException(code: 'camera_access_denied'),
    );
    await it.hearFromEngine();
    expect(find.textContaining('Allow camera access'), findsOne);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a photo joins its chat when the reader has left it', (
    tester,
  ) async {
    final it = await start(tester);
    await choose(tester, 'Take photo');
    await it.leave();
    cameras.chosen.complete([XFile(fileNamed('a.png', onePixelPng))]);
    await it.hearFromEngine();
    await it.finishAttaching();
    expect(filesIn(it), hasLength(1));
  });

  testWidgets('a photo that Android lost with the app comes back', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final it = await start(tester);
    await it.leave();
    cameras.lost = LostDataResponse(
      files: [XFile(fileNamed('a.png', onePixelPng))],
    );
    await it.show();
    await it.hearFromEngine();
    expect(filesIn(it), isEmpty);

    await it.leave();
    await it.set(Setting.picking, true, server: server, chat: '#garden');
    await it.show();
    await it.hearFromEngine();
    await it.finishAttaching();
    expect(filesIn(it), hasLength(1));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a guest logs in first', (tester) async {
    final it = await start(tester);
    await it.know(tokenHost: _host.single);
    await tester.pump();
    await choose(tester, 'Log in to send files');
    expect(it.logins, 1);
    await it.know(tokenHost: _host.single, account: 'ada');
    await tester.tap(find.byTooltip('Attach'));
    await tester.pumpAndSettle();
    expect(find.text('Take photo'), findsOne);
    expect(find.text('Log in to send files'), findsNothing);
  });

  testWidgets('there is no button where files cannot go', (tester) async {
    final it = await start(tester);
    await it.know();
    await tester.pump();
    expect(find.byTooltip('Attach'), findsNothing);
  });

  testWidgets('the button stays while the connection comes back', (
    tester,
  ) async {
    final it = await start(tester);
    await it.set(Setting.fileHosts, _host, server: server);
    await it.know(phase: ConnectionPhase.disconnected);
    await tester.pump();
    expect(find.byTooltip('Attach'), findsOne);
  });
}
