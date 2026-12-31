import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../data/net/sample_files.dart';
import '../engine/engine_fixture.dart';
import 'live_app.dart';
import 'saved_app.dart';

Shared _shared({
  String text = '',
  List<ReceivedFile> files = const [],
  MissingFiles? missing,
}) => (text: text, files: SynchronousFuture((files: files, missing: missing)));

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  /// Two servers, of which only the first one has a file host.
  Future<AppFolders> phone() async {
    final folders = newFolders();
    await saveValues(folders, (values) {
      saveServer(
        values,
        'one',
        name: 'Fernwood',
        port: 1,
        isSecure: true,
        channels: ['#tea', '#design'],
      );
      saveServer(values, 'two', name: 'Dunes', port: 1, channels: ['#sand']);
      values.of(Setting.fileHosts, server: 'one').value = [
        'https://files.example.test',
      ];
    });
    return folders;
  }

  Draft draftIn(WidgetTester tester, String server, String chat) {
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    final session = startup.connections![server]!;
    return startup.drafts.read(server, session.fold(chat));
  }

  File newFile(List<int> content) {
    final folder = Directory.systemTemp.createTempSync('shared');
    addTearDown(() => folder.deleteSync(recursive: true));
    return File('${folder.path}/1')..writeAsBytesSync(content);
  }

  bool isEnabled(WidgetTester tester, String chat) =>
      tester.widget<ListTile>(find.widgetWithText(ListTile, chat)).enabled;

  testWidgets('a text that starts the app joins the draft of a chat', (
    tester,
  ) async {
    await tester.open(
      await phone(),
      shared: Stream.value(_shared(text: 'look at this')),
    );
    await tester.untilShown('Choose a chat');
    expect(isEnabled(tester, '#tea'), isTrue);
    await tester.tapText('#sand');
    await tester.untilShown('look at this');
    expect(draftIn(tester, 'two', '#sand').text, 'look at this');
    await tester.leave();
  });

  testWidgets('a file goes where a host takes it, under a safe name', (
    tester,
  ) async {
    final file = newFile(utf8.encode('words'));
    await tester.open(
      await phone(),
      shared: Stream.value(
        _shared(
          files: [(file: file, name: '../../notes.txt')],
          missing: .tooMuch,
        ),
      ),
    );
    await tester.untilShown('Choose a chat');
    expect(find.textContaining('Share fewer or smaller files'), findsOne);
    expect(isEnabled(tester, '#sand'), isFalse);
    expect(find.text('This server does not support that'), findsOne);
    await tester.enterText(find.byType(TextField).last, 'TEA');
    await tester.until(() => find.text('#design').evaluate().isEmpty);
    await tester.tapText('#tea');
    await tester.until(
      () => draftIn(tester, 'one', '#tea').attachments.isNotEmpty,
    );
    expect(
      draftIn(tester, 'one', '#tea').attachments.single,
      endsWith('/_.._notes.txt'),
    );
    expect(file.existsSync(), isFalse);
    await tester.leave();
  });

  testWidgets('says when a file could not be read', (tester) async {
    await tester.open(
      await phone(),
      shared: Stream.value(_shared(missing: .unreadable)),
    );
    await tester.untilShown('Choose a chat');
    expect(find.textContaining('We could not open a file'), findsOne);
    expect(find.textContaining('Share fewer or smaller files'), findsNothing);
    await tester.leave();
  });

  testWidgets('nothing stays of what the reader does not want', (tester) async {
    final (first, second) = (newFile([1]), newFile([2]));
    final shared = StreamController<Shared>();
    await tester.open(await phone(), shared: shared.stream);
    shared.add(_shared(files: [(file: first, name: 'a.txt')]));
    await tester.untilShown('Choose a chat');
    shared.add(_shared(files: [(file: second, name: 'b.txt')]));
    await tester.until(() => !first.existsSync());
    expect(second.existsSync(), isTrue);
    await tester.until(() => find.text('Choose a chat').evaluate().length == 1);
    await tester.tapAt(const Offset(10, 10));
    await tester.until(() => !second.existsSync());
    expect(draftIn(tester, 'one', '#tea').isEmpty, isTrue);
    await tester.leave();
  });

  testWidgets('a picture loses the name that tells when it was taken', (
    tester,
  ) async {
    final (photo, note) = (newFile(onePixelPng), newFile(utf8.encode('words')));
    await tester.open(
      await phone(),
      shared: Stream.value(
        _shared(
          files: [
            (file: photo, name: 'PXL_20260801_104512345'),
            (file: note, name: 'notes.txt'),
          ],
        ),
      ),
    );
    await tester.untilShown('Choose a chat');
    await tester.tapText('#tea');
    await tester.until(
      () => draftIn(tester, 'one', '#tea').attachments.length == 2,
    );
    expect(draftIn(tester, 'one', '#tea').attachments, [
      matches(RegExp(r'/photo-\d{4}-\d\d-\d\d-\d{6}\.png$')),
      endsWith('/notes.txt'),
    ]);
    await tester.leave();
  });

  testWidgets('a text never becomes a command', (tester) async {
    final shared = StreamController<Shared>();
    await tester.open(await phone(), shared: shared.stream);
    Future<void> share(String text) async {
      shared.add(_shared(text: text));
      await tester.untilShown('Choose a chat');
      await tester.tapText('#sand');
      await tester.until(() => find.text('Choose a chat').evaluate().isEmpty);
    }

    await share('\x02/raw QUIT');
    await tester.untilShown('//raw QUIT');
    await share(' /oper ada');
    await tester.until(
      () => draftIn(tester, 'two', '#sand').text.contains('oper'),
    );
    expect(
      draftIn(tester, 'two', '#sand').text,
      allOf(contains('//raw QUIT'), contains('\n'), contains(' /oper ada')),
    );
    await tester.leave();
  });

  testWidgets('of two that start the app, the first leaves nothing', (
    tester,
  ) async {
    final (first, second) = (newFile([1]), newFile([2]));
    await tester.open(
      await phone(),
      shared: Stream.fromIterable([
        _shared(files: [(file: first, name: 'a.txt')]),
        _shared(files: [(file: second, name: 'b.txt')]),
      ]),
    );
    await tester.until(() => !first.existsSync());
    await tester.untilShown('Choose a chat');
    expect(second.existsSync(), isTrue);
    await tester.leave();
  });

  testWidgets('the chats show before the files are copied', (tester) async {
    final copied = Completer<SharedFiles>();
    final file = newFile([1]);
    await tester.open(
      await phone(),
      shared: Stream.value((text: '', files: copied.future)),
    );
    await tester.untilShown('Choose a chat');
    expect(find.byType(LinearProgressIndicator), findsOne);
    expect(isEnabled(tester, '#tea'), isFalse);
    expect(isEnabled(tester, '#sand'), isFalse);
    await tester.tapAt(const Offset(10, 10));
    await tester.until(() => find.text('Choose a chat').evaluate().isEmpty);
    copied.complete((files: [(file: file, name: null)], missing: null));
    await tester.until(() => !file.existsSync());
    await tester.leave();
  });
}
